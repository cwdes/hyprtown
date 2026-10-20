//! The pages ("views") the game shows, on CEF's UI thread (the main thread: every CEF callback
//! below runs there, except audio, which has its own path in `handlers`).
//!
//! State lives in a thread-local, and no borrow of it is ever held across a call into CEF: CEF
//! may call straight back (a resize asks for the view's size), and those callbacks read it.

use crate::handlers::{self, Shared};
use agora_browser_protocol::{self as proto, Rect, ToClient, ToHost, address, policy, transport::SharedMemory};
use cef::*;
use std::cell::{Cell, RefCell};
use std::collections::{HashMap, HashSet, VecDeque};
use std::os::fd::{FromRawFd, OwnedFd};
use std::sync::Arc;

/// More changed rectangles than this in one list are merged into their bounding box.
const MAX_RECTS: usize = 32;

pub struct View {
    pub id: u32,
    pub browser: Browser,
    /// The profile it belongs to (an agent screen's loads only the agent pages: policy.rs).
    pub profile: String,
    /// The size asked for, in device pixels, and the device pixels per CSS pixel.
    pub width: u32,
    pub height: u32,
    pub scale: f32,
    pub fps: u32,
    pub hidden: bool,
    /// The shared memory the game reads (renewed, with a new serial, when the size changes).
    serial: u32,
    shm: Option<SharedMemory>,
    shm_width: u32,
    shm_height: u32,
    /// The page as last painted (RGBA), and the dropdown CEF draws separately over it.
    composed: Vec<u8>,
    popup_rect: Rect,
    popup_pixels: Vec<u8>,
    popup_visible: bool,
    /// Slots the game is still reading; what each slot lacks; what changed since the last frame
    /// the game was given; whether a paint is waiting for a free slot.
    busy: [bool; 2],
    pending: [Vec<Rect>; 2],
    since: Vec<Rect>,
    waiting: bool,
    /// The page's selected text, as CEF last reported it: what Ctrl+C copies to the game's clipboard.
    selection: String,
    /// Where relative mouse movement has taken the pointer (CSS pixels), while the page holds it.
    wander: Option<(f32, f32)>,
    /// Where the pointer was when the page took it (the click on its game, mostly): mouse look keeps it there.
    anchor: Option<(i32, i32)>,
    /// The frame whose page holds the pointer (renderer.rs's shim), if one does.
    pointer_frame: Option<Frame>,
    /// The frames (by identifier) whose focus is on something editable, as their renderers last said
    /// (renderer.rs): a text field has the keyboard while any does. Kept per frame because a frame
    /// that loses the focus to another (an iframe) may say so before or after the other says it has it.
    editing: HashSet<String>,
}

struct WaitingOpen {
    view: u32,
    profile: String,
    url: String,
    width: u32,
    height: u32,
    scale: f32,
    fps: u32,
}

struct PendingPopup {
    opener: u32,
    profile: String,
    url: String,
    foreground: bool,
    width: u32,
    height: u32,
    scale: f32,
    fps: u32,
}

pub struct State {
    shared: Arc<Shared>,
    client: Client,
    /// profile -> its context, and whether it has finished initializing.
    contexts: HashMap<String, (RequestContext, bool)>,
    waiting_opens: Vec<WaitingOpen>,
    deferred: Vec<ToHost>,
    views: HashMap<u32, View>,
    by_browser: HashMap<i32, u32>,
    next_host_view: u32,
    popups: VecDeque<PendingPopup>,
    next_request: u32,
    files: HashMap<u32, FileDialogCallback>,
    dialogs: HashMap<u32, (i32, JsdialogCallback)>,
    downloads_asked: HashMap<u32, (BeforeDownloadCallback, String)>,
    downloads_running: HashMap<u32, DownloadItemCallback>,
}

/// Sizes CEF asks for while it is creating a browser we don't know yet.
#[derive(Clone, Copy)]
struct Size {
    width: u32,
    height: u32,
    scale: f32,
}

thread_local! {
    static STATE: RefCell<Option<State>> = const { RefCell::new(None) };
    /// browser id -> size, read by CEF's size callbacks (kept apart from STATE so they never collide with a borrow).
    static SIZES: RefCell<HashMap<i32, Size>> = RefCell::new(HashMap::new());
    static NEXT_SIZE: Cell<Option<Size>> = const { Cell::new(None) };
    /// browser id -> how far the page's "screen" has moved under it during a pointer lock (CSS pixels), read by
    /// CEF's screen_point (apart from STATE, like SIZES). See MouseDelta.
    static SHIFTS: RefCell<HashMap<i32, (i32, i32)>> = RefCell::new(HashMap::new());
    /// Set while this code creates a browser itself, so on_after_created knows it is not a page's popup.
    static CREATING: Cell<bool> = const { Cell::new(false) };
}

fn with<R>(f: impl FnOnce(&mut State) -> R) -> Option<R> {
    STATE.with(|s| s.try_borrow_mut().ok().and_then(|mut s| s.as_mut().map(f)))
}

fn send(message: ToClient) {
    if let Some(out) = with(|s| s.shared.out.clone()) {
        out.send(&message, None);
    }
}

pub fn install(shared: Arc<Shared>) {
    let client = handlers::client();
    STATE.with(|s| {
        *s.borrow_mut() = Some(State {
            shared,
            client,
            contexts: HashMap::new(),
            waiting_opens: Vec::new(),
            deferred: Vec::new(),
            views: HashMap::new(),
            by_browser: HashMap::new(),
            next_host_view: proto::HOST_VIEW_BASE,
            popups: VecDeque::new(),
            next_request: 1,
            files: HashMap::new(),
            dialogs: HashMap::new(),
            downloads_asked: HashMap::new(),
            downloads_running: HashMap::new(),
        })
    });
}

pub fn uninstall() {
    let state = STATE.with(|s| s.borrow_mut().take());
    drop(state);
}

pub fn count() -> usize {
    with(|s| s.views.len()).unwrap_or(0)
}

pub fn close_all() {
    let browsers: Vec<Browser> = with(|s| s.views.values().map(|v| v.browser.clone()).collect()).unwrap_or_default();
    for b in browsers {
        if let Some(h) = b.host() {
            h.close_browser(1);
        }
    }
}

fn browser_of(view: u32) -> Option<Browser> {
    with(|s| s.views.get(&view).map(|v| v.browser.clone())).flatten()
}

pub fn view_of(browser: &Browser) -> Option<u32> {
    let id = browser.identifier();
    with(|s| s.by_browser.get(&id).copied()).flatten()
}

/// Whether a page of `profile` may load `url` (policy.rs, with the agent pages the game named).
pub fn may_load(profile: &str, url: &str) -> bool {
    let pages = with(|s| s.shared.agent_pages.clone()).unwrap_or_default();
    policy::may_load(profile, url, &pages)
}

/// What a refused load says, by whose profile refused it.
pub fn refusal(profile: &str) -> &'static str {
    if policy::is_agent_profile(profile) {
        "This screen shows only Hyprtown's own pages of the agents' work."
    } else if profile.starts_with("preview-") {
        "This screen shows only its project's own preview."
    } else {
        "Hyprtown's agent pages never open in your own browser."
    }
}

/// The profile of the view showing `browser`: its view's, else (a browser still being made, whose first navigation
/// comes before it is a view) the folder of its request context. "" if neither is known, which the rules treat as the
/// owner's: an agent page then loads nowhere.
pub fn profile_of(browser: &Browser) -> String {
    let id = browser.identifier();
    if let Some(profile) = with(|s| s.by_browser.get(&id).and_then(|v| s.views.get(v)).map(|v| v.profile.clone())).flatten() {
        return profile;
    }
    let path = browser.host().and_then(|h| h.request_context()).map(|c| CefString::from(&c.cache_path()).to_string()).unwrap_or_default();
    let root = with(|s| s.shared.cache_root.clone()).unwrap_or_default();
    match path.strip_prefix(&root).map(|rest| rest.trim_start_matches('/')) {
        Some(name) if !root.is_empty() && profile_name_ok(name) => name.to_string(),
        _ => String::new(),
    }
}

fn profile_name_ok(name: &str) -> bool {
    !name.is_empty() && name.len() <= 56 && name.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_' || b == b'-')
}

/// The profile's request context once it is initialized; until then `None`, and the open
/// waits in `waiting_opens` (a context on disk initializes asynchronously, and a browser made
/// on it before then is refused).
fn context_for(profile: &str) -> Result<Option<RequestContext>, ()> {
    if !profile_name_ok(profile) {
        return Err(());
    }
    if let Some(entry) = with(|s| s.contexts.get(profile).cloned()).flatten() {
        return Ok(entry.1.then_some(entry.0));
    }
    let root = with(|s| s.shared.cache_root.clone()).ok_or(())?;
    let path = format!("{root}/{profile}");
    // A project's preview keeps nothing from one start of the browser to the next: its folder (its
    // cache and its site's storage) starts empty (policy.rs, DECISIONS 205).
    if policy::preview_project(profile).is_some() {
        let _ = std::fs::remove_dir_all(&path);
    }
    crate::private_dir(&path).map_err(|_| ())?;
    // The owner's sessions are kept; an agent screen's or a preview's never are (nothing of its
    // browsing outlives the run).
    let settings = RequestContextSettings {
        cache_path: path.as_str().into(),
        persist_session_cookies: if policy::confined(profile) { 0 } else { 1 },
        ..Default::default()
    };
    let pages = with(|s| s.shared.agent_pages.clone()).unwrap_or_default();
    let mut handler = handlers::context_handler(profile.to_string(), pages);
    let context = request_context_create_context(Some(&settings), Some(&mut handler)).ok_or(())?;
    with(|s| s.contexts.insert(profile.to_string(), (context, false)));
    Ok(None)
}

/// A profile's context finished initializing: the pages waiting for it open.
pub fn context_ready(profile: &str) {
    let opens = with(|s| {
        if let Some(entry) = s.contexts.get_mut(profile) {
            entry.1 = true;
        }
        let (now, later): (Vec<_>, Vec<_>) = s.waiting_opens.drain(..).partition(|o| o.profile == profile);
        s.waiting_opens = later;
        now
    })
    .unwrap_or_default();
    let ids: Vec<u32> = opens.iter().map(|o| o.view).collect();
    for o in opens {
        open(o.view, &o.profile, &o.url, o.width, o.height, o.scale, o.fps);
    }
    // What the game asked of those pages while they waited (a frame rate, a resize, focus), in order.
    let deferred = with(|s| {
        let (now, later): (Vec<_>, Vec<_>) = s.deferred.drain(..).partition(|m| message_view(m).is_some_and(|v| ids.contains(&v)));
        s.deferred = later;
        now
    })
    .unwrap_or_default();
    for m in deferred {
        handle(m);
    }
}

/// The view a message is about, if any.
fn message_view(m: &ToHost) -> Option<u32> {
    use ToHost::*;
    match m {
        Close { view } | Resize { view, .. } | Navigate { view, .. } | Back { view } | Forward { view } | Reload { view, .. }
        | Stop { view } | Hidden { view, .. } | Focus { view, .. } | FrameRate { view, .. } | MouseMove { view, .. }
        | MouseButton { view, .. } | Wheel { view, .. } | Key { view, .. } | Text { view, .. } | Edit { view, .. }
        | Mute { view, .. } | Zoom { view, .. } | ExitFullscreen { view } | MouseDelta { view, .. } | ReleasePointer { view } => Some(*view),
        _ => None,
    }
}

/// The page's size in CSS pixels for CEF (its "view rect").
pub fn view_rect(browser: Option<&Browser>) -> (i32, i32) {
    let size = browser
        .and_then(|b| SIZES.with(|s| s.borrow().get(&b.identifier()).copied()))
        .or_else(|| NEXT_SIZE.with(|n| n.get()))
        .unwrap_or(Size { width: 1280, height: 720, scale: 1.0 });
    (((size.width as f32 / size.scale).round() as i32).max(1), ((size.height as f32 / size.scale).round() as i32).max(1))
}

/// Where a point of the page is on its "screen": the same point, moved by the jumps mouse look has made (MouseDelta).
pub fn screen_shift(browser: Option<&Browser>) -> (i32, i32) {
    browser.and_then(|b| SHIFTS.with(|s| s.borrow().get(&b.identifier()).copied())).unwrap_or((0, 0))
}

pub fn scale_of(browser: Option<&Browser>) -> f32 {
    browser
        .and_then(|b| SIZES.with(|s| s.borrow().get(&b.identifier()).copied()))
        .or_else(|| NEXT_SIZE.with(|n| n.get()))
        .map(|s| s.scale)
        .unwrap_or(1.0)
}

fn clamp_size(width: u32, height: u32, scale: f32) -> (u32, u32, f32) {
    (width.clamp(16, proto::MAX_SIDE), height.clamp(16, proto::MAX_SIDE), scale.clamp(0.5, 4.0))
}

fn new_view(id: u32, browser: Browser, profile: &str, width: u32, height: u32, scale: f32, fps: u32) -> View {
    View {
        id,
        browser,
        profile: profile.to_string(),
        width,
        height,
        scale,
        fps,
        hidden: false,
        serial: 0,
        shm: None,
        shm_width: 0,
        shm_height: 0,
        composed: Vec::new(),
        popup_rect: Rect::default(),
        popup_pixels: Vec::new(),
        popup_visible: false,
        busy: [false; 2],
        pending: [Vec::new(), Vec::new()],
        since: Vec::new(),
        waiting: false,
        selection: String::new(),
        wander: None,
        anchor: None,
        pointer_frame: None,
        editing: HashSet::new(),
    }
}

/// A page took or gave back the pointer (renderer.rs's shim).
pub fn pointer_lock(browser: &Browser, frame: Option<Frame>, locked: bool) {
    let id = browser.identifier();
    SHIFTS.with(|s| s.borrow_mut().remove(&id));
    let view = with(|s| {
        let view = *s.by_browser.get(&id)?;
        let v = s.views.get_mut(&view)?;
        v.pointer_frame = if locked { frame } else { None };
        v.anchor = None;
        Some(view)
    })
    .flatten();
    if let Some(view) = view {
        send(ToClient::PointerLock { view, locked });
    }
}

/// A frame's focus moved onto (`on`) or off something editable (renderer.rs): the game hears when a
/// text field starts or stops having the keyboard.
pub fn editing(browser: &Browser, frame: String, on: bool) {
    let id = browser.identifier();
    let changed = with(|s| {
        let view = *s.by_browser.get(&id)?;
        let v = s.views.get_mut(&view)?;
        let before = !v.editing.is_empty();
        if on {
            v.editing.insert(frame);
        } else {
            v.editing.remove(&frame);
        }
        let now = !v.editing.is_empty();
        (before != now).then_some((view, now))
    })
    .flatten();
    if let Some((view, on)) = changed {
        send(ToClient::Editing { view, on });
    }
}

/// A new document in the main frame, or its renderer gone: nothing in the old one has the keyboard.
pub fn editing_reset(browser: &Browser) {
    let id = browser.identifier();
    let was = with(|s| {
        let view = *s.by_browser.get(&id)?;
        let v = s.views.get_mut(&view)?;
        let was = !v.editing.is_empty();
        v.editing.clear();
        was.then_some(view)
    })
    .flatten();
    if let Some(view) = was {
        send(ToClient::Editing { view, on: false });
    }
}

pub fn selection_changed(browser: &Browser, text: String) {
    let id = browser.identifier();
    with(|s| {
        if let Some(view) = s.by_browser.get(&id).copied()
            && let Some(v) = s.views.get_mut(&view)
        {
            v.selection = text;
        }
    });
}

/// Hands the page's selection to the game's clipboard (the page's own clipboard is Chromium's,
/// inside the host, with no display to share it through).
fn copy_out(view: u32) {
    let text = with(|s| s.views.get(&view).map(|v| v.selection.clone())).flatten().unwrap_or_default();
    if !text.is_empty() {
        send(ToClient::Clipboard { view, text: text.chars().take(1_000_000).collect() });
    }
}

// ---------------------------------------------------------------------------------------------
// Messages from the game

pub fn handle(message: ToHost) {
    // A page still waiting for its profile to open keeps what is asked of it until it exists.
    if let Some(view) = message_view(&message) {
        let waiting = with(|s| s.waiting_opens.iter().any(|o| o.view == view)).unwrap_or(false);
        if waiting {
            with(|s| {
                if s.deferred.len() < 1024 {
                    s.deferred.push(message);
                }
            });
            return;
        }
    }
    match message {
        ToHost::Open { view, profile, url, width, height, scale, fps } => open(view, &profile, &url, width, height, scale, fps),
        ToHost::Close { view } => {
            if let Some(b) = browser_of(view)
                && let Some(h) = b.host()
            {
                h.close_browser(1);
            }
        }
        ToHost::Resize { view, width, height, scale } => {
            let (width, height, scale) = clamp_size(width, height, scale);
            let Some(b) = browser_of(view) else { return };
            with(|s| {
                if let Some(v) = s.views.get_mut(&view) {
                    v.width = width;
                    v.height = height;
                    v.scale = scale;
                }
            });
            SIZES.with(|s| s.borrow_mut().insert(b.identifier(), Size { width, height, scale }));
            if let Some(h) = b.host() {
                h.notify_screen_info_changed();
                h.was_resized();
            }
        }
        ToHost::Navigate { view, url } => {
            // The game sends what its address bar resolved; checked again here.
            if !address::allowed(&url) {
                send(ToClient::Notice { view, text: "Only web addresses (http and https) open here.".into() });
                return;
            }
            let profile = with(|s| s.views.get(&view).map(|v| v.profile.clone())).flatten().unwrap_or_default();
            if !may_load(&profile, &url) {
                send(ToClient::Notice { view, text: refusal(&profile).into() });
                return;
            }
            if let Some(f) = browser_of(view).and_then(|b| b.main_frame()) {
                f.load_url(Some(&url.as_str().into()));
            }
        }
        ToHost::Back { view } => {
            if let Some(b) = browser_of(view) {
                b.go_back();
            }
        }
        ToHost::Forward { view } => {
            if let Some(b) = browser_of(view) {
                b.go_forward();
            }
        }
        ToHost::Reload { view, ignore_cache } => {
            if let Some(b) = browser_of(view) {
                if ignore_cache { b.reload_ignore_cache() } else { b.reload() }
            }
        }
        ToHost::Stop { view } => {
            if let Some(b) = browser_of(view) {
                b.stop_load();
            }
        }
        ToHost::Hidden { view, hidden } => {
            let Some(b) = browser_of(view) else { return };
            with(|s| {
                if let Some(v) = s.views.get_mut(&view) {
                    v.hidden = hidden;
                }
            });
            if let Some(h) = b.host() {
                h.was_hidden(hidden as i32);
                if !hidden {
                    h.invalidate(PaintElementType::VIEW);
                }
            }
        }
        ToHost::Focus { view, focused } => {
            if let Some(h) = browser_of(view).and_then(|b| b.host()) {
                h.set_focus(focused as i32);
            }
        }
        ToHost::FrameRate { view, fps } => {
            let fps = fps.clamp(1, 240);
            with(|s| {
                if let Some(v) = s.views.get_mut(&view) {
                    v.fps = fps;
                }
            });
            if let Some(h) = browser_of(view).and_then(|b| b.host()) {
                h.set_windowless_frame_rate(fps as i32);
            }
        }
        ToHost::MouseMove { view, x, y, modifiers, leave } => {
            let (x, y) = to_css(view, x, y);
            with(|s| {
                if let Some(v) = s.views.get_mut(&view) {
                    v.wander = Some((x as f32, y as f32));
                }
            });
            if let Some(h) = browser_of(view).and_then(|b| b.host()) {
                h.send_mouse_move_event(Some(&MouseEvent { x, y, modifiers }), leave as i32);
            }
        }
        ToHost::MouseDelta { view, dx, dy, modifiers } => {
            // Relative movement under a pointer lock. A real lock sends every move to the element holding the pointer;
            // here a move goes to whatever is under the pointer, and nowhere once it is off the page (mouse look
            // stopped after a turn had carried it past the game). So the pointer stays within a few pixels of where the
            // page took it (on the game it was clicked on): whenever it strays further it jumps back, and the page's
            // "screen" moves along by as much (screen_point). Blink reckons movementX/Y from the screen position,
            // which goes on just as the mouse went, so the jumps never show.
            let Some(b) = browser_of(view) else { return };
            let scale = with(|s| s.views.get(&view).map(|v| v.scale)).flatten().unwrap_or(1.0);
            let (w, h) = view_rect(Some(&b));
            // From wherever the pointer last was, so the first movement is the mouse's, not a jump.
            let at = with(|s| {
                let v = s.views.get_mut(&view)?;
                let (x, y) = v.wander.get_or_insert((w as f32 / 2.0, h as f32 / 2.0));
                let (ax, ay) = *v.anchor.get_or_insert((x.round() as i32, y.round() as i32));
                *x += dx as f32 / scale;
                *y += dy as f32 / scale;
                let (px, py) = (x.round() as i32, y.round() as i32);
                let jump = |p: i32, a: i32| if (p - a).abs() > 4 { p - a } else { 0 };
                let (jx, jy) = (jump(px, ax), jump(py, ay));
                *x -= jx as f32;
                *y -= jy as f32;
                Some(((px - jx, py - jy), (jx, jy)))
            })
            .flatten();
            let Some(((x, y), (jx, jy))) = at else { return };
            if jx != 0 || jy != 0 {
                SHIFTS.with(|s| {
                    let mut s = s.borrow_mut();
                    let shift = s.entry(b.identifier()).or_insert((0, 0));
                    shift.0 += jx;
                    shift.1 += jy;
                });
            }
            if let Some(host) = b.host() {
                host.send_mouse_move_event(Some(&MouseEvent { x, y, modifiers }), 0);
            }
        }
        ToHost::MouseButton { view, x, y, modifiers, button, up, clicks } => {
            if let Some(h) = browser_of(view).and_then(|b| b.host()) {
                // While the page holds the pointer, a click is where the pointer has wandered to.
                let held = with(|s| s.views.get(&view).and_then(|v| v.pointer_frame.as_ref().and(v.wander))).flatten();
                let (x, y) = match held {
                    Some((hx, hy)) => (hx.round() as i32, hy.round() as i32),
                    None => to_css(view, x, y),
                };
                let kind = match button {
                    proto::button::MIDDLE => MouseButtonType::MIDDLE,
                    proto::button::RIGHT => MouseButtonType::RIGHT,
                    _ => MouseButtonType::LEFT,
                };
                h.send_mouse_click_event(Some(&MouseEvent { x, y, modifiers }), kind, up as i32, clicks.clamp(1, 3) as i32);
            }
        }
        ToHost::Wheel { view, x, y, modifiers, dx, dy } => {
            if let Some(h) = browser_of(view).and_then(|b| b.host()) {
                let (x, y) = to_css(view, x, y);
                h.send_mouse_wheel_event(Some(&MouseEvent { x, y, modifiers }), dx.clamp(-2400, 2400), dy.clamp(-2400, 2400));
            }
        }
        ToHost::Key { view, kind, modifiers, windows_code, native_code, character, unmodified } => {
            if let Some(h) = browser_of(view).and_then(|b| b.host()) {
                let type_ = match kind {
                    proto::key_kind::RAWKEYDOWN => KeyEventType::RAWKEYDOWN,
                    proto::key_kind::KEYDOWN => KeyEventType::KEYDOWN,
                    proto::key_kind::KEYUP => KeyEventType::KEYUP,
                    _ => KeyEventType::CHAR,
                };
                let event = KeyEvent {
                    size: std::mem::size_of::<sys::cef_key_event_t>(),
                    type_,
                    modifiers,
                    windows_key_code: windows_code,
                    native_key_code: native_code,
                    is_system_key: 0,
                    character,
                    unmodified_character: unmodified,
                    focus_on_editable_field: 0,
                };
                h.send_key_event(Some(&event));
            }
            let ctrl = modifiers & proto::flags::CONTROL != 0;
            if kind == proto::key_kind::RAWKEYDOWN && ctrl && (windows_code == 0x43 || windows_code == 0x58) {
                copy_out(view);
            }
        }
        ToHost::Text { view, text } => {
            if let Some(h) = browser_of(view).and_then(|b| b.host()) {
                let text: String = text.chars().filter(|c| !c.is_control() || *c == '\n' || *c == '\t').take(20_000).collect();
                // An invalid range (u32::MAX both ends) replaces the selection, as typing does; CEF ignores a missing one.
                h.ime_commit_text(Some(&text.as_str().into()), Some(&cef::Range { from: u32::MAX, to: u32::MAX }), 0);
            }
        }
        ToHost::Edit { view, command } => {
            let Some(b) = browser_of(view) else { return };
            let Some(f) = b.focused_frame().or_else(|| b.main_frame()) else { return };
            if command == proto::edit::CUT || command == proto::edit::COPY {
                copy_out(view);
            }
            match command {
                proto::edit::UNDO => f.undo(),
                proto::edit::REDO => f.redo(),
                proto::edit::CUT => f.cut(),
                proto::edit::COPY => f.copy(),
                proto::edit::PASTE => f.paste(),
                proto::edit::SELECT_ALL => f.select_all(),
                proto::edit::DELETE => f.del(),
                _ => {}
            }
        }
        ToHost::FrameDone { view, serial, slot } => frame_done(view, serial, slot),
        ToHost::FilesChosen { request, paths } => {
            if let Some(cb) = with(|s| s.files.remove(&request)).flatten() {
                if paths.is_empty() {
                    cb.cancel();
                } else {
                    let mut list = CefStringList::new();
                    for p in &paths {
                        list.append(p);
                    }
                    cb.cont(Some(&mut list));
                }
            }
        }
        ToHost::DialogAnswer { request, ok, text } => {
            if let Some((_, cb)) = with(|s| s.dialogs.remove(&request)).flatten() {
                cb.cont(ok as i32, Some(&text.as_str().into()));
            }
        }
        ToHost::DownloadAnswer { download, accept } => {
            let asked = with(|s| s.downloads_asked.remove(&download)).flatten();
            if let Some((cb, name)) = asked {
                if accept {
                    let folder = with(|s| s.shared.downloads.clone()).unwrap_or_default();
                    let _ = std::fs::create_dir_all(&folder);
                    let path = unique_path(&folder, &name);
                    cb.cont(Some(&path.as_str().into()), 0);
                }
                // Not continued: CEF cancels the download when the callback goes.
            }
        }
        ToHost::DownloadCancel { download } => {
            if let Some(cb) = with(|s| s.downloads_running.remove(&download)).flatten() {
                cb.cancel();
            }
        }
        ToHost::Mute { view, muted } => {
            if let Some(h) = browser_of(view).and_then(|b| b.host()) {
                h.set_audio_muted(muted as i32);
            }
        }
        ToHost::Zoom { view, level } => {
            if let Some(h) = browser_of(view).and_then(|b| b.host()) {
                h.set_zoom_level(level.clamp(-5.0, 9.0));
            }
        }
        ToHost::ReleasePointer { view } => {
            let frame = with(|s| s.views.get_mut(&view).and_then(|v| v.pointer_frame.take())).flatten();
            if let Some(f) = frame {
                f.execute_java_script(Some(&crate::renderer::RELEASE.into()), None, 0);
            }
        }
        ToHost::ExitFullscreen { view } => {
            if let Some(h) = browser_of(view).and_then(|b| b.host()) {
                h.exit_fullscreen(1);
            }
        }
        ToHost::Hello { .. } | ToHost::Shutdown => {}
    }
}

/// Device pixels from the game to CEF's CSS pixels.
fn to_css(view: u32, x: i32, y: i32) -> (i32, i32) {
    let scale = with(|s| s.views.get(&view).map(|v| v.scale)).flatten().unwrap_or(1.0);
    ((x as f32 / scale).round() as i32, (y as f32 / scale).round() as i32)
}

fn open(view: u32, profile: &str, url: &str, width: u32, height: u32, scale: f32, fps: u32) {
    if view >= proto::HOST_VIEW_BASE || with(|s| s.views.contains_key(&view)).unwrap_or(true) {
        return;
    }
    let mut context = match context_for(profile) {
        Ok(Some(c)) => c,
        Ok(None) => {
            with(|s| s.waiting_opens.push(WaitingOpen { view, profile: profile.to_string(), url: url.to_string(), width, height, scale, fps }));
            return;
        }
        Err(()) => {
            send(ToClient::Crashed { view, reason: format!("No profile named “{profile}”.") });
            return;
        }
    };
    let agent = policy::is_agent_profile(profile);
    let url = if address::allowed(url) && may_load(profile, url) { url.to_string() } else { "about:blank".to_string() };
    let (width, height, scale) = clamp_size(width, height, scale);
    let fps = fps.clamp(1, 240);
    let window_info = WindowInfo { windowless_rendering_enabled: 1, ..Default::default() };
    // An agent screen's pages are documents from records: no script runs in them at all. A project's
    // preview is its site, whose scripts run (confined to its own origin by policy.rs).
    let settings = BrowserSettings {
        windowless_frame_rate: fps as i32,
        background_color: 0xFF000000,
        javascript: if agent { cef::State::DISABLED } else { cef::State::DEFAULT },
        ..Default::default()
    };
    let Some(mut client) = with(|s| s.client.clone()) else { return };
    NEXT_SIZE.with(|n| n.set(Some(Size { width, height, scale })));
    CREATING.with(|c| c.set(true));
    let browser = browser_host_create_browser_sync(Some(&window_info), Some(&mut client), Some(&url.as_str().into()), Some(&settings), None, Some(&mut context));
    CREATING.with(|c| c.set(false));
    NEXT_SIZE.with(|n| n.set(None));
    let Some(browser) = browser else {
        send(ToClient::Crashed { view, reason: "The browser could not open a page.".into() });
        return;
    };
    let id = browser.identifier();
    SIZES.with(|s| s.borrow_mut().insert(id, Size { width, height, scale }));
    with(|s| {
        s.by_browser.insert(id, view);
        s.views.insert(view, new_view(view, browser.clone(), profile, width, height, scale, fps));
        s.shared.audio_views.lock().unwrap().insert(id, view);
    });
    if let Some(h) = browser.host() {
        h.notify_screen_info_changed();
        h.was_resized();
    }
}

fn unique_path(folder: &str, name: &str) -> String {
    let clean: String = name
        .chars()
        .map(|c| if c == '/' || c == '\\' || c.is_control() { '_' } else { c })
        .collect::<String>()
        .trim_start_matches('.')
        .chars()
        .take(200)
        .collect();
    let clean = if clean.trim().is_empty() { "download".to_string() } else { clean };
    let (stem, ext) = match clean.rfind('.') {
        Some(i) if i > 0 => (clean[..i].to_string(), clean[i..].to_string()),
        _ => (clean.clone(), String::new()),
    };
    let mut path = format!("{folder}/{clean}");
    let mut n = 1;
    while std::path::Path::new(&path).exists() {
        path = format!("{folder}/{stem} ({n}){ext}");
        n += 1;
    }
    path
}

// ---------------------------------------------------------------------------------------------
// Painting

fn merge(list: &mut Vec<Rect>, add: &[Rect]) {
    list.extend(add.iter().copied().filter(|r| !r.is_empty()));
    if list.len() > MAX_RECTS {
        let all = list.iter().fold(Rect::default(), |a, r| a.union(*r));
        list.clear();
        list.push(all);
    }
}

impl View {
    /// Makes the shared memory match a paint of `w` by `h`, telling the game when it is new.
    fn ensure_surface(&mut self, w: u32, h: u32, out: &crate::outbox::Outbox) -> bool {
        if self.shm.is_some() && self.shm_width == w && self.shm_height == h {
            return true;
        }
        let slot_bytes = (w as usize) * (h as usize) * 4;
        let Ok(shm) = SharedMemory::create("agora-browser-view", slot_bytes * proto::SLOTS as usize) else {
            return false;
        };
        let dup = unsafe { libc::fcntl(shm.fd(), libc::F_DUPFD_CLOEXEC, 0) };
        if dup < 0 {
            return false;
        }
        self.serial += 1;
        self.shm = Some(shm);
        self.shm_width = w;
        self.shm_height = h;
        self.composed = vec![0; slot_bytes];
        let full = Rect::new(0, 0, w as i32, h as i32);
        self.pending = [vec![full], vec![full]];
        self.since = vec![full];
        self.busy = [false; 2];
        out.send(
            &ToClient::Surface { view: self.id, serial: self.serial, width: w, height: h, slot_bytes: slot_bytes as u64 },
            Some(unsafe { OwnedFd::from_raw_fd(dup) }),
        );
        true
    }

    fn mark(&mut self, rects: &[Rect]) {
        merge(&mut self.pending[0], rects);
        merge(&mut self.pending[1], rects);
        merge(&mut self.since, rects);
    }

    /// Writes what changed into a free slot and tells the game; with no slot free, waits for one.
    fn publish(&mut self, out: &crate::outbox::Outbox) {
        if self.since.is_empty() {
            return;
        }
        let Some(slot) = (0..2).find(|&s| !self.busy[s]) else {
            self.waiting = true;
            return;
        };
        self.waiting = false;
        let (w, h) = (self.shm_width as usize, self.shm_height as usize);
        let slot_bytes = w * h * 4;
        let popup = if self.popup_visible { Some(self.popup_rect.clamp(w as i32, h as i32)) } else { None };
        let Some(shm) = self.shm.as_mut() else { return };
        let dst = &mut shm.bytes_mut()[slot * slot_bytes..(slot + 1) * slot_bytes];
        for r in self.pending[slot].iter() {
            let r = r.clamp(w as i32, h as i32);
            for row in r.y as usize..(r.y + r.h) as usize {
                let a = (row * w + r.x as usize) * 4;
                let b = a + r.w as usize * 4;
                dst[a..b].copy_from_slice(&self.composed[a..b]);
            }
        }
        if let Some(p) = popup.filter(|p| !p.is_empty()) {
            let pw = self.popup_rect.w as usize;
            for row in 0..p.h as usize {
                let sy = (p.y - self.popup_rect.y) as usize + row;
                let sx = (p.x - self.popup_rect.x) as usize;
                let s0 = (sy * pw + sx) * 4;
                let s1 = s0 + p.w as usize * 4;
                if s1 > self.popup_pixels.len() {
                    break;
                }
                let d0 = ((p.y as usize + row) * w + p.x as usize) * 4;
                dst[d0..d0 + (s1 - s0)].copy_from_slice(&self.popup_pixels[s0..s1]);
            }
            // The other slot must take the dropdown too.
            let other = 1 - slot;
            merge(&mut self.pending[other], &[p]);
        }
        self.pending[slot].clear();
        if let Some(p) = popup {
            // This slot's dropdown pixels differ from `composed`: when it closes they come back from there.
            self.pending[slot].push(p);
        }
        self.busy[slot] = true;
        let rects = std::mem::take(&mut self.since);
        out.send(
            &ToClient::Frame { view: self.id, serial: self.serial, slot: slot as u8, width: w as u32, height: h as u32, rects },
            None,
        );
    }
}

pub fn on_paint(browser: &Browser, popup: bool, dirty: &[Rect], buffer: &[u8], w: u32, h: u32) {
    let id = browser.identifier();
    with(|s| {
        let Some(&view) = s.by_browser.get(&id) else { return };
        let out = s.shared.out.clone();
        let Some(v) = s.views.get_mut(&view) else { return };
        if popup {
            if v.popup_pixels.len() != buffer.len() {
                v.popup_pixels = vec![0; buffer.len()];
            }
            let full = Rect::new(0, 0, w as i32, h as i32);
            proto::copy_rect_bgra_to_rgba(buffer, &mut v.popup_pixels, w as usize, full);
            v.popup_rect.w = w as i32;
            v.popup_rect.h = h as i32;
            let r = v.popup_rect;
            v.mark(&[r]);
        } else {
            if !v.ensure_surface(w, h, &out) {
                return;
            }
            let rects: Vec<Rect> = dirty.iter().map(|r| r.clamp(w as i32, h as i32)).filter(|r| !r.is_empty()).collect();
            for r in &rects {
                proto::copy_rect_bgra_to_rgba(buffer, &mut v.composed, w as usize, *r);
            }
            v.mark(&rects);
        }
        v.publish(&out);
    });
}

pub fn on_popup_show(browser: &Browser, show: bool) {
    let id = browser.identifier();
    with(|s| {
        let Some(&view) = s.by_browser.get(&id) else { return };
        let out = s.shared.out.clone();
        let Some(v) = s.views.get_mut(&view) else { return };
        v.popup_visible = show;
        let r = v.popup_rect;
        v.mark(&[r]);
        if !show {
            v.popup_pixels.clear();
        }
        v.publish(&out);
    });
}

pub fn on_popup_size(browser: &Browser, rect: Rect) {
    let id = browser.identifier();
    with(|s| {
        let Some(&view) = s.by_browser.get(&id) else { return };
        let Some(v) = s.views.get_mut(&view) else { return };
        let old = v.popup_rect;
        let k = v.scale;
        v.popup_rect = Rect::new((rect.x as f32 * k).round() as i32, (rect.y as f32 * k).round() as i32, (rect.w as f32 * k).round() as i32, (rect.h as f32 * k).round() as i32);
        let new = v.popup_rect;
        v.mark(&[old, new]);
    });
}

fn frame_done(view: u32, serial: u32, slot: u8) {
    with(|s| {
        let out = s.shared.out.clone();
        let Some(v) = s.views.get_mut(&view) else { return };
        if serial != v.serial || slot as usize >= 2 {
            return;
        }
        v.busy[slot as usize] = false;
        if v.waiting || !v.since.is_empty() {
            v.publish(&out);
        }
    });
}

// ---------------------------------------------------------------------------------------------
// Life of a browser

pub fn before_popup(opener: &Browser, url: &str, foreground: bool, user_gesture: bool) -> Option<u32> {
    let opener_id = view_of(opener)?;
    if !user_gesture {
        send(ToClient::Notice { view: opener_id, text: "The page tried to open a window by itself; that was blocked.".into() });
        return None;
    }
    if !url.is_empty() && !address::allowed(url) {
        send(ToClient::Notice { view: opener_id, text: "The page tried to open something that isn't a web page; that was blocked.".into() });
        return None;
    }
    let (width, height, scale, fps) = with(|s| s.views.get(&opener_id).map(|v| (v.width, v.height, v.scale, v.fps))).flatten()?;
    let profile = with(|s| s.views.get(&opener_id).map(|v| v.profile.clone())).flatten().unwrap_or_default();
    if policy::confined(&profile) {
        // An agent screen or a preview shows the one page it was given; it opens no other.
        send(ToClient::Notice { view: opener_id, text: "This screen shows only its own page.".into() });
        return None;
    }
    with(|s| s.popups.push_back(PendingPopup { opener: opener_id, profile, url: url.to_string(), foreground, width, height, scale, fps }));
    NEXT_SIZE.with(|n| n.set(Some(Size { width, height, scale })));
    Some(fps)
}

pub fn popup_aborted() {
    with(|s| s.popups.pop_front());
    NEXT_SIZE.with(|n| n.set(None));
}

pub fn after_created(browser: &Browser) {
    if CREATING.with(|c| c.get()) {
        return;
    }
    let id = browser.identifier();
    let Some(Some(p)) = with(|s| s.popups.pop_front()) else {
        // A browser nobody asked for: close it.
        if let Some(h) = browser.host() {
            h.close_browser(1);
        }
        return;
    };
    NEXT_SIZE.with(|n| n.set(None));
    SIZES.with(|s| s.borrow_mut().insert(id, Size { width: p.width, height: p.height, scale: p.scale }));
    let view = with(|s| {
        let view = s.next_host_view;
        s.next_host_view += 1;
        s.by_browser.insert(id, view);
        s.views.insert(view, new_view(view, browser.clone(), &p.profile, p.width, p.height, p.scale, p.fps));
        s.shared.audio_views.lock().unwrap().insert(id, view);
        view
    });
    if let Some(view) = view {
        send(ToClient::Popup { view, opener: p.opener, url: p.url, foreground: p.foreground });
    }
}

pub fn before_close(browser: &Browser) {
    let id = browser.identifier();
    SIZES.with(|s| s.borrow_mut().remove(&id));
    SHIFTS.with(|s| s.borrow_mut().remove(&id));
    let view = with(|s| {
        s.shared.audio_views.lock().unwrap().remove(&id);
        s.dialogs.retain(|_, (b, _)| *b != id);
        let view = s.by_browser.remove(&id)?;
        s.views.remove(&view);
        Some(view)
    })
    .flatten();
    if let Some(view) = view {
        send(ToClient::Closed { view });
    }
}

// ---------------------------------------------------------------------------------------------
// What the page asks of the game

pub fn file_dialog(browser: &Browser, mode: u8, title: String, default_path: String, filters: Vec<String>, cb: FileDialogCallback) -> bool {
    let Some(view) = view_of(browser) else { return false };
    let request = with(|s| {
        let r = s.next_request;
        s.next_request += 1;
        s.files.insert(r, cb);
        r
    });
    let Some(request) = request else { return false };
    send(ToClient::FileDialog { view, request, mode, title, default_path, filters });
    true
}

pub fn js_dialog(browser: &Browser, kind: u8, origin: String, message: String, default_text: String, cb: JsdialogCallback) -> bool {
    let Some(view) = view_of(browser) else { return false };
    let id = browser.identifier();
    let request = with(|s| {
        let r = s.next_request;
        s.next_request += 1;
        s.dialogs.insert(r, (id, cb));
        r
    });
    let Some(request) = request else { return false };
    send(ToClient::Dialog { view, request, kind, origin, message, default_text });
    true
}

pub fn download_asked(browser: &Browser, download: u32, name: String, size: i64, mime: String, cb: BeforeDownloadCallback) -> bool {
    let Some(view) = view_of(browser) else { return false };
    with(|s| s.downloads_asked.insert(download, (cb, name.clone())));
    send(ToClient::DownloadAsk { view, download, name, size, mime });
    true
}

pub fn download_updated(download: u32, received: i64, total: i64, done: bool, failed: bool, path: String, cb: Option<DownloadItemCallback>) {
    with(|s| {
        if done || failed {
            s.downloads_running.remove(&download);
        } else if let Some(cb) = cb {
            s.downloads_running.insert(download, cb);
        }
    });
    send(ToClient::DownloadState { download, received, total, done, failed, path });
}

pub fn notify(browser: &Browser, message: impl FnOnce(u32) -> ToClient) {
    if let Some(view) = view_of(browser) {
        send(message(view));
    }
}
