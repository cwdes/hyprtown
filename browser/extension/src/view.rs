//! `BrowserEngine` and `BrowserView`, the classes the world uses.

use crate::engine::{Engine, Incoming, host_beside};
use crate::gpu::{self, Drawn, Picture};
use crate::input::{self, Clicks};
use agora_browser_protocol::{self as proto, ToClient, ToHost, address, transport::SharedMemory};
use godot::classes::{AudioStreamGenerator, AudioStreamGeneratorPlayback, AudioStreamPlayer, AudioStreamPlayer3D, Engine as GodotEngine, IRefCounted, InputEventKey, Object, RefCounted, Texture2D};
use godot::global::MouseButton;
use godot::prelude::*;
use std::cell::RefCell;
use std::collections::{HashMap, VecDeque};
use std::path::PathBuf;
use std::time::{Duration, Instant};

/// Seconds of sound kept queued ahead of the speakers: enough to ride out a slow frame, little
/// enough that the picture and the sound stay together (the picture takes about a frame).
const AUDIO_AHEAD: f32 = 0.06;
/// More than this queued (the game stalled) and the oldest is dropped, so the sound catches up.
const AUDIO_MOST: f32 = 0.25;

struct EngineState {
    engine: Option<Engine>,
    status: String,
    chromium: String,
    /// view id -> the BrowserView (by instance id: the view owns itself; a freed one is closed).
    views: HashMap<u32, InstanceId>,
    downloads: HashMap<u32, u32>,
    next_view: u32,
    polled_frame: u64,
}

thread_local! {
    static STATE: RefCell<EngineState> = RefCell::new(EngineState {
        engine: None,
        status: "off".into(),
        chromium: String::new(),
        views: HashMap::new(),
        downloads: HashMap::new(),
        next_view: 1,
        polled_frame: u64::MAX,
    });
}

fn send(message: ToHost) -> bool {
    STATE.with(|s| s.borrow().engine.as_ref().map(|e| e.send(&message).is_ok()).unwrap_or(false))
}

/// The folder this library was loaded from.
fn library_dir() -> Option<PathBuf> {
    let mut info: libc::Dl_info = unsafe { std::mem::zeroed() };
    let here = library_dir as *const ();
    if unsafe { libc::dladdr(here.cast(), &mut info) } == 0 || info.dli_fname.is_null() {
        return None;
    }
    let path = unsafe { std::ffi::CStr::from_ptr(info.dli_fname) }.to_string_lossy().into_owned();
    std::fs::canonicalize(path).ok()?.parent().map(|p| p.to_path_buf())
}

fn host_path() -> Option<PathBuf> {
    let dir = library_dir()?;
    let host = host_beside(&dir.join("lib"));
    host.exists().then_some(host)
}

pub fn stop_engine() {
    let engine = STATE.with(|s| {
        let mut s = s.borrow_mut();
        s.status = "off".into();
        s.views.clear();
        s.engine.take()
    });
    if let Some(e) = engine {
        e.shutdown(Duration::from_secs(3));
    }
}

/// Once per frame: what the host said, handed to the views; their pictures uploaded; their
/// sound fed to their speakers.
pub fn poll_once() {
    let frame = GodotEngine::singleton().get_process_frames();
    let first = STATE.with(|s| {
        let mut s = s.borrow_mut();
        if s.polled_frame == frame {
            false
        } else {
            s.polled_frame = frame;
            true
        }
    });
    if first {
        poll();
    }
}

fn view_gd(id: u32) -> Option<Gd<BrowserView>> {
    let instance = STATE.with(|s| s.borrow().views.get(&id).copied())?;
    Gd::<BrowserView>::try_from_instance_id(instance).ok()
}

fn poll() {
    // Drain the channel first (no borrow of anything held while views run their signals).
    let mut messages: Vec<(ToClient, Option<std::os::fd::OwnedFd>)> = Vec::new();
    let mut gone = false;
    STATE.with(|s| {
        let s = s.borrow();
        let Some(e) = s.engine.as_ref() else { return };
        while messages.len() < 4096 {
            match e.try_recv() {
                Some(Incoming::Message(m, fd)) => messages.push((m, fd)),
                Some(Incoming::Gone) => {
                    gone = true;
                    break;
                }
                None => break,
            }
        }
    });
    // Only the newest frame of each view is drawn (what changed in the ones before it is drawn with it); every other
    // slot is handed back at once, the newest once it is in the picture.
    let mut newest: HashMap<u32, usize> = HashMap::new();
    for (i, (m, _)) in messages.iter().enumerate() {
        if let ToClient::Frame { view, .. } = m {
            newest.insert(*view, i);
        }
    }
    for (i, (m, fd)) in messages.into_iter().enumerate() {
        match m {
            ToClient::Ready { chromium, .. } => STATE.with(|s| {
                let mut s = s.borrow_mut();
                s.status = "ready".into();
                s.chromium = chromium;
            }),
            ToClient::Log { .. } => {}
            ToClient::Frame { view, serial, slot, width, height, rects } => {
                let latest = newest.get(&view) == Some(&i);
                let kept = match view_gd(view) {
                    Some(mut v) => v.bind_mut().offer(serial, slot, width, height, &rects, latest),
                    None => false,
                };
                if !kept {
                    send(ToHost::FrameDone { view, serial, slot });
                }
            }
            ToClient::Surface { view, serial, width, height, slot_bytes } => {
                if let (Some(mut v), Some(fd)) = (view_gd(view), fd) {
                    v.bind_mut().surface(fd, serial, width, height, slot_bytes as usize);
                }
            }
            ToClient::Popup { view, opener, url, foreground } => {
                let gd = BrowserView::adopt(view, &url);
                if let Some(mut o) = view_gd(opener) {
                    let (w, h, scale, fps) = {
                        let b = o.bind();
                        (b.width, b.height, b.scale, b.fps)
                    };
                    {
                        let mut g = gd.clone();
                        let mut b = g.bind_mut();
                        b.width = w;
                        b.height = h;
                        b.scale = scale;
                        b.fps = fps;
                    }
                    o.emit_signal("popup_opened", &[gd.to_variant(), foreground.to_variant()]);
                } else {
                    send(ToHost::Close { view });
                }
            }
            ToClient::DownloadAsk { view, download, name, size, mime } => {
                STATE.with(|s| s.borrow_mut().downloads.insert(download, view));
                if let Some(mut v) = view_gd(view) {
                    v.emit_signal("download_asked", &[download.to_variant(), name.to_variant(), size.to_variant(), mime.to_variant()]);
                } else {
                    send(ToHost::DownloadAnswer { download, accept: false });
                }
            }
            ToClient::DownloadState { download, received, total, done, failed, path } => {
                let view = STATE.with(|s| s.borrow().downloads.get(&download).copied());
                if let Some(mut v) = view.and_then(view_gd) {
                    v.emit_signal("download_changed", &[download.to_variant(), received.to_variant(), total.to_variant(), done.to_variant(), failed.to_variant(), path.to_variant()]);
                }
            }
            other => {
                if let Some(view) = view_of(&other)
                    && let Some(v) = view_gd(view)
                {
                    BrowserView::dispatch(v, other);
                }
            }
        }
    }
    if gone {
        let ids: Vec<u32> = STATE.with(|s| {
            let mut s = s.borrow_mut();
            s.status = "stopped".into();
            if let Some(e) = s.engine.take() {
                // Already gone; this only reaps it.
                e.shutdown(Duration::from_millis(200));
            }
            s.views.keys().copied().collect()
        });
        for id in ids {
            if let Some(mut v) = view_gd(id) {
                v.emit_signal("crashed", &["The browser stopped.".to_variant()]);
            }
        }
    }
    // Pictures and sound, every frame (also when no message came).
    let ids: Vec<u32> = STATE.with(|s| s.borrow().views.keys().copied().collect());
    for id in ids {
        if let Some(mut v) = view_gd(id) {
            let (done, first) = v.bind_mut().draw_frames();
            for (serial, slot) in done {
                send(ToHost::FrameDone { view: id, serial, slot });
            }
            if first {
                v.emit_signal("frame_drawn", &[]);
            }
            v.bind_mut().feed_audio();
        }
    }
    gpu::tick();
}

fn view_of(m: &ToClient) -> Option<u32> {
    use ToClient::*;
    match m {
        Cursor { view, .. } | Address { view, .. } | Title { view, .. } | Loading { view, .. } | Progress { view, .. } | LoadFailed { view, .. }
        | Closed { view } | Fullscreen { view, .. } | AudioStart { view, .. } | Audio { view, .. } | AudioStop { view } | FileDialog { view, .. }
        | Crashed { view, .. } | PointerLock { view, .. } | Notice { view, .. } | Dialog { view, .. } | Clipboard { view, .. }
        | Editing { view, .. } => Some(*view),
        _ => None,
    }
}

// ---------------------------------------------------------------------------------------------

/// The browser itself: starts and stops the host (one for the whole game), opens pages.
#[derive(GodotClass)]
#[class(base=Object, init)]
pub struct BrowserEngine {
    base: Base<Object>,
}

#[godot_api]
impl BrowserEngine {
    /// Whether the host was built and sits beside this library.
    #[func]
    fn is_built() -> bool {
        host_path().is_some()
    }

    /// "off", "starting", "ready", "stopped" (it went away) or "failed: <why>".
    #[func]
    fn status() -> GString {
        STATE.with(|s| GString::from(s.borrow().status.as_str()))
    }

    #[func]
    fn chromium_version() -> GString {
        STATE.with(|s| GString::from(s.borrow().chromium.as_str()))
    }

    /// The host's process id while it runs, else 0 (tests stop it to see the screens recover).
    #[func]
    fn host_pid() -> i64 {
        STATE.with(|s| s.borrow().engine.as_ref().map(|e| e.pid() as i64).unwrap_or(0))
    }

    /// Starts the host if it isn't running. Profiles live in folders under `cache_root`; saved
    /// downloads go to `downloads`; the agent screens' pages are at `agent_pages`
    /// (`http://127.0.0.1:<port>/screen/`, the Agora server's; "" for none), the only place an
    /// agent profile loads from and the one place the owner's never does (protocol's policy.rs).
    #[func]
    fn start(cache_root: GString, downloads: GString, agent_pages: GString) -> bool {
        let running = STATE.with(|s| s.borrow_mut().engine.as_mut().map(|e| e.alive()).unwrap_or(false));
        if running {
            return true;
        }
        let Some(host) = host_path() else {
            STATE.with(|s| s.borrow_mut().status = "failed: the browser is not built (tools/build_browser.sh)".into());
            return false;
        };
        let locale = std::env::var("LANG").ok().and_then(|l| l.split('.').next().map(|s| s.replace('_', "-"))).filter(|l| !l.is_empty() && l != "C").unwrap_or("en-US".into());
        match Engine::start(&host, &cache_root.to_string(), &downloads.to_string(), &locale, &agent_pages.to_string()) {
            Ok(engine) => {
                STATE.with(|s| {
                    let mut s = s.borrow_mut();
                    s.engine = Some(engine);
                    s.status = "starting".into();
                });
                true
            }
            Err(e) => {
                STATE.with(|s| s.borrow_mut().status = format!("failed: {e}"));
                false
            }
        }
    }

    /// Closes every page and stops the host.
    #[func]
    fn stop() {
        stop_engine();
    }

    /// Pumps the host's messages now (it also happens once a frame by itself; twice in one frame
    /// does nothing more).
    #[func]
    fn poll() {
        poll_once();
    }

    /// A new page of `profile` at `size` device pixels, `scale` device pixels per CSS pixel,
    /// painting at most `fps` times a second. Null when the host isn't running.
    #[func]
    fn open(profile: GString, url: GString, size: Vector2i, scale: f32, fps: i32) -> Option<Gd<BrowserView>> {
        let running = STATE.with(|s| s.borrow().engine.is_some());
        if !running {
            return None;
        }
        let id = STATE.with(|s| {
            let mut s = s.borrow_mut();
            let id = s.next_view;
            s.next_view += 1;
            id
        });
        let url = url.to_string();
        let url = if url.is_empty() { "about:blank".to_string() } else { address::address(&url).unwrap_or("about:blank".into()) };
        let gd = BrowserView::adopt(id, &url);
        {
            let mut g = gd.clone();
            let mut b = g.bind_mut();
            b.width = size.x.max(16) as u32;
            b.height = size.y.max(16) as u32;
            b.scale = scale;
            b.fps = fps.clamp(1, 240) as u32;
        }
        send(ToHost::Open { view: id, profile: profile.to_string(), url, width: size.x.max(16) as u32, height: size.y.max(16) as u32, scale, fps: fps.clamp(1, 240) as u32 });
        Some(gd)
    }

    /// How pages reach the GPU here ("path": "mapped", "buffer" or "cpu") and what the rendering device offers for
    /// importing Chromium's own textures (its Vulkan extensions, by their commands).
    #[func]
    fn gpu_report() -> VarDictionary {
        gpu::report()
    }

    /// What the address bar would open for `typed`: {"url": ...} or {"error": ...}.
    #[func]
    fn resolve_address(typed: GString) -> Dictionary<GString, GString> {
        let mut d = Dictionary::new();
        match address::address(&typed.to_string()) {
            Ok(url) => d.set("url", url.as_str()),
            Err(why) => d.set("error", why.as_str()),
        }
        d
    }
}

// ---------------------------------------------------------------------------------------------

/// One page.
#[derive(GodotClass)]
#[class(base=RefCounted, no_init)]
pub struct BrowserView {
    base: Base<RefCounted>,
    id: u32,
    width: u32,
    height: u32,
    scale: f32,
    fps: u32,
    picture: Picture,
    shm: Option<(u32, SharedMemory, u32, u32, usize)>,
    /// The newest frame not yet drawn (serial, slot, width, height), and what changed since the last one drawn.
    pending: Option<(u32, u8, u32, u32)>,
    since: Vec<proto::Rect>,
    frame_size: Vector2i,
    has_frame: bool,
    url: String,
    title: String,
    loading: bool,
    can_back: bool,
    can_forward: bool,
    cursor: i64,
    fullscreen: bool,
    /// A text field in the page has the keyboard (the host's `Editing`).
    editing: bool,
    closed: bool,
    clicks: Clicks,
    last_mouse: (i32, i32),
    /// Mouse look's movement smaller than a pixel, kept for the next move (slow aiming adds up instead of vanishing).
    delta_rest: Vector2,
    // Sound: the two speakers, and what waits for them.
    speakers: Option<(Gd<AudioStreamPlayer3D>, Gd<AudioStreamPlayer3D>)>,
    /// Or one player of both channels, where nothing is placed in the world (the Browser panel).
    stereo: Option<Gd<AudioStreamPlayer>>,
    audio_rate: u32,
    audio: VecDeque<[f32; 2]>,
    audio_playing: bool,
    // Measures.
    frames: u64,
    frame_times: VecDeque<Instant>,
    upload_ms: f64,
    recent_ms: VecDeque<f64>,
    flight_ms: f64,
    audio_dropped: u64,
    audio_received: u64,
    /// Frames the speakers ran dry (Godot's generator skips: sound arrived late).
    audio_skips: i64,
}

#[godot_api]
impl IRefCounted for BrowserView {}

#[godot_api]
impl BrowserView {
    #[signal]
    fn address_changed(url: GString);
    #[signal]
    fn title_changed(title: GString);
    #[signal]
    fn loading_changed(loading: bool);
    #[signal]
    fn progress_changed(progress: f32);
    #[signal]
    fn load_failed(code: i32, text: GString, url: GString);
    #[signal]
    fn cursor_changed(kind: i32);
    #[signal]
    fn frame_drawn();
    #[signal]
    fn popup_opened(view: Gd<BrowserView>, foreground: bool);
    #[signal]
    fn closed();
    #[signal]
    fn crashed(reason: GString);
    #[signal]
    fn fullscreen_changed(on: bool);
    #[signal]
    fn pointer_lock_changed(locked: bool);
    #[signal]
    fn notice(text: GString);
    #[signal]
    fn clipboard(text: GString);
    #[signal]
    fn dialog_requested(request: i64, kind: i32, origin: GString, message: GString, default_text: GString);
    #[signal]
    fn file_dialog_requested(request: i64, mode: i32, title: GString, default_path: GString, filters: PackedStringArray);
    #[signal]
    fn download_asked(download: i64, name: GString, size: i64, mime: GString);
    #[signal]
    fn download_changed(download: i64, received: i64, total: i64, done: bool, failed: bool, path: GString);
    #[signal]
    fn audio_changed(playing: bool);
    /// A text field in the page took the keyboard (true) or gave it back (false).
    #[signal]
    fn editing_changed(on: bool);

    #[func]
    fn get_id(&self) -> i64 {
        self.id as i64
    }
    /// The page's picture: a texture with mipmaps (made on the GPU where there is one).
    #[func]
    fn get_texture(&self) -> Gd<Texture2D> {
        self.picture.texture()
    }
    /// Whether a picture has arrived since the page opened.
    #[func]
    fn has_frame(&self) -> bool {
        self.has_frame
    }
    /// The picture's size in device pixels (the page's, once it has painted).
    #[func]
    fn get_frame_size(&self) -> Vector2i {
        self.frame_size
    }
    #[func]
    fn get_url(&self) -> GString {
        GString::from(self.url.as_str())
    }
    #[func]
    fn get_title(&self) -> GString {
        GString::from(self.title.as_str())
    }
    #[func]
    fn is_loading(&self) -> bool {
        self.loading
    }
    #[func]
    fn can_go_back(&self) -> bool {
        self.can_back
    }
    #[func]
    fn can_go_forward(&self) -> bool {
        self.can_forward
    }
    #[func]
    fn get_cursor(&self) -> i64 {
        self.cursor
    }
    #[func]
    fn is_fullscreen(&self) -> bool {
        self.fullscreen
    }
    #[func]
    fn is_closed(&self) -> bool {
        self.closed
    }
    #[func]
    fn is_playing_audio(&self) -> bool {
        self.audio_playing
    }
    /// Whether a text field in the page has the keyboard (the browser's renderer says when focus moves).
    #[func]
    fn is_editing(&self) -> bool {
        self.editing
    }

    /// {frames, fps (last second), upload_ms (mean of recent uploads), audio_queued_ms, audio_dropped,
    /// audio_received (sample frames), audio_rate}.
    #[func]
    fn get_stats(&self) -> VarDictionary {
        let mut d = VarDictionary::new();
        let recent = self.frame_times.iter().filter(|t| t.elapsed() < Duration::from_secs(1)).count();
        d.set("frames", self.frames as i64);
        d.set("fps", recent as i64);
        d.set("upload_ms", self.upload_ms);
        d.set("audio_queued_ms", if self.audio_rate > 0 { self.audio.len() as f64 * 1000.0 / self.audio_rate as f64 } else { 0.0 });
        d.set("audio_dropped", self.audio_dropped as i64);
        d.set("audio_received", self.audio_received as i64);
        d.set("audio_rate", self.audio_rate as i64);
        d.set("audio_skips", self.audio_skips);
        // How pictures reach the GPU ("mapped", "buffer", "cpu"), the mip levels, and the copy threads' last copy.
        d.set("path", self.picture.path());
        d.set("mipmaps", self.picture.mipmaps() as i64);
        d.set("copy_ms", self.picture.copy_ms);
        d.set("upload_last_ms", self.picture.last_ms);
        // Of the last 600 (the page's first three, its loading, aside): the 95th percentile and the most.
        let mut recent: Vec<f64> = self.recent_ms.iter().copied().collect();
        recent.sort_by(|a, b| a.total_cmp(b));
        d.set("upload_p95_ms", recent.get((recent.len() * 95 / 100).min(recent.len().saturating_sub(1))).copied().unwrap_or(0.0));
        d.set("upload_most_ms", recent.last().copied().unwrap_or(0.0));
        d
    }

    /// Opens what was typed in an address bar (a web address, or words to search for). Returns
    /// "" or why it can't open.
    #[func]
    fn navigate(&mut self, typed: GString) -> GString {
        match address::address(&typed.to_string()) {
            Ok(url) => {
                send(ToHost::Navigate { view: self.id, url });
                GString::new()
            }
            Err(why) => GString::from(why.as_str()),
        }
    }
    #[func]
    fn go_back(&mut self) {
        send(ToHost::Back { view: self.id });
    }
    #[func]
    fn go_forward(&mut self) {
        send(ToHost::Forward { view: self.id });
    }
    #[func]
    fn reload(&mut self, ignore_cache: bool) {
        send(ToHost::Reload { view: self.id, ignore_cache });
    }
    #[func]
    fn stop(&mut self) {
        send(ToHost::Stop { view: self.id });
    }
    /// A hidden page paints nothing (and costs nothing to draw); it still runs and plays.
    #[func]
    fn set_hidden(&mut self, hidden: bool) {
        send(ToHost::Hidden { view: self.id, hidden });
    }
    #[func]
    fn set_focused(&mut self, focused: bool) {
        send(ToHost::Focus { view: self.id, focused });
    }
    #[func]
    fn set_frame_rate(&mut self, fps: i32) {
        self.fps = fps.clamp(1, 240) as u32;
        send(ToHost::FrameRate { view: self.id, fps: self.fps });
    }
    #[func]
    fn resize(&mut self, size: Vector2i, scale: f32) {
        self.width = size.x.max(16) as u32;
        self.height = size.y.max(16) as u32;
        self.scale = scale;
        send(ToHost::Resize { view: self.id, width: self.width, height: self.height, scale });
    }
    #[func]
    fn set_muted(&mut self, muted: bool) {
        send(ToHost::Mute { view: self.id, muted });
    }
    #[func]
    fn set_zoom(&mut self, level: f64) {
        send(ToHost::Zoom { view: self.id, level });
    }
    /// Takes the pointer back from the page (Esc while it holds it, or leaving the screen).
    #[func]
    fn release_pointer(&mut self) {
        send(ToHost::ReleasePointer { view: self.id });
    }
    #[func]
    fn exit_fullscreen(&mut self) {
        send(ToHost::ExitFullscreen { view: self.id });
    }
    #[func]
    fn close(&mut self) {
        if !self.closed {
            send(ToHost::Close { view: self.id });
        }
    }

    // Input. Positions are in the picture's device pixels.

    #[func]
    fn mouse_move(&mut self, position: Vector2) {
        let (x, y) = (position.x.round() as i32, position.y.round() as i32);
        self.last_mouse = (x, y);
        send(ToHost::MouseMove { view: self.id, x, y, modifiers: input::modifiers_now(), leave: false });
    }
    #[func]
    fn mouse_leave(&mut self) {
        let (x, y) = self.last_mouse;
        send(ToHost::MouseMove { view: self.id, x, y, modifiers: input::modifiers_now(), leave: true });
    }
    /// Relative movement while the page holds the pointer (a game's mouse look).
    #[func]
    fn mouse_delta(&mut self, relative: Vector2) {
        let total = relative + self.delta_rest;
        let (dx, dy) = (total.x.round(), total.y.round());
        self.delta_rest = total - Vector2::new(dx, dy);
        if dx != 0.0 || dy != 0.0 {
            send(ToHost::MouseDelta { view: self.id, dx: dx as i32, dy: dy as i32, modifiers: input::modifiers_now() });
        }
    }
    /// A button (Godot's MouseButton: left, right, middle) pressed or released.
    #[func]
    fn mouse_button(&mut self, position: Vector2, button: MouseButton, pressed: bool) {
        let (x, y) = (position.x.round() as i32, position.y.round() as i32);
        self.last_mouse = (x, y);
        let b = match button {
            MouseButton::RIGHT => proto::button::RIGHT,
            MouseButton::MIDDLE => proto::button::MIDDLE,
            MouseButton::LEFT => proto::button::LEFT,
            _ => return,
        };
        let clicks = if pressed { self.clicks.press(x, y, b) } else { self.clicks.current() };
        send(ToHost::MouseButton { view: self.id, x, y, modifiers: input::modifiers_now(), button: b, up: !pressed, clicks });
    }
    /// Scrolls by `delta` pixels (positive y scrolls down the page).
    #[func]
    fn mouse_wheel(&mut self, position: Vector2, delta: Vector2) {
        let (x, y) = (position.x.round() as i32, position.y.round() as i32);
        send(ToHost::Wheel { view: self.id, x, y, modifiers: input::modifiers_now(), dx: -delta.x.round() as i32, dy: -delta.y.round() as i32 });
    }
    /// A key event, as Godot gave it.
    #[func]
    fn key(&mut self, event: Gd<InputEventKey>) {
        for m in input::key_events(self.id, &event) {
            send(m);
        }
    }
    /// Types `text` where the page's caret is (a paste, an input method's word).
    #[func]
    fn insert_text(&mut self, text: GString) {
        send(ToHost::Text { view: self.id, text: text.to_string() });
    }
    /// One of `edit`'s commands: 0 undo, 1 redo, 2 cut, 3 copy, 4 paste, 5 select all, 6 delete.
    #[func]
    fn edit(&mut self, command: i32) {
        send(ToHost::Edit { view: self.id, command: command.clamp(0, 6) as u8 });
    }

    // Answers to what the page asked.

    #[func]
    fn answer_dialog(&mut self, request: i64, ok: bool, text: GString) {
        send(ToHost::DialogAnswer { request: request as u32, ok, text: text.to_string() });
    }
    #[func]
    fn choose_files(&mut self, request: i64, paths: PackedStringArray) {
        send(ToHost::FilesChosen { request: request as u32, paths: paths.as_slice().iter().map(|p| p.to_string()).collect() });
    }
    #[func]
    fn answer_download(&mut self, download: i64, accept: bool) {
        send(ToHost::DownloadAnswer { download: download as u32, accept });
    }
    #[func]
    fn cancel_download(&mut self, download: i64) {
        send(ToHost::DownloadCancel { download: download as u32 });
    }

    /// The page's sound plays from these two (its left and right channels); null stops it.
    #[func]
    fn set_speakers(&mut self, left: Option<Gd<AudioStreamPlayer3D>>, right: Option<Gd<AudioStreamPlayer3D>>) {
        self.speakers = match (left, right) {
            (Some(l), Some(r)) => Some((l, r)),
            _ => None,
        };
        self.stereo = None;
        self.audio_playing = false;
        if self.audio_rate > 0 {
            self.prepare_speakers();
        }
    }

    /// The page's sound plays from this one player, its left and right channels as they are (the
    /// Browser panel's, which has no place in the world); null stops it. Replaces any speakers.
    #[func]
    fn set_stereo_speaker(&mut self, player: Option<Gd<AudioStreamPlayer>>) {
        self.stereo = player;
        if self.stereo.is_some() {
            self.speakers = None;
        }
        self.audio_playing = false;
        if self.audio_rate > 0 {
            self.prepare_speakers();
        }
    }
}

impl BrowserView {
    fn adopt(id: u32, url: &str) -> Gd<BrowserView> {
        let gd = Gd::from_init_fn(|base| BrowserView {
            base,
            id,
            width: 1280,
            height: 720,
            scale: 1.0,
            fps: 60,
            picture: Picture::new(),
            shm: None,
            pending: None,
            since: Vec::new(),
            frame_size: Vector2i::ZERO,
            has_frame: false,
            url: url.to_string(),
            title: String::new(),
            loading: true,
            can_back: false,
            can_forward: false,
            cursor: 0,
            fullscreen: false,
            closed: false,
            clicks: Clicks::default(),
            last_mouse: (0, 0),
            delta_rest: Vector2::ZERO,
            speakers: None,
            stereo: None,
            audio_rate: 0,
            audio: VecDeque::new(),
            audio_playing: false,
            editing: false,
            frames: 0,
            frame_times: VecDeque::new(),
            upload_ms: 0.0,
            recent_ms: VecDeque::new(),
            flight_ms: 0.0,
            audio_dropped: 0,
            audio_received: 0,
            audio_skips: 0,
        });
        STATE.with(|s| s.borrow_mut().views.insert(id, gd.instance_id()));
        gd
    }

    fn surface(&mut self, fd: std::os::fd::OwnedFd, serial: u32, width: u32, height: u32, slot_bytes: usize) {
        if slot_bytes != (width as usize) * (height as usize) * 4 {
            return;
        }
        if let Ok(map) = SharedMemory::map(fd, slot_bytes * proto::SLOTS as usize, false) {
            // A copy still reading the old memory finishes first; a frame waiting in it is gone with it.
            self.picture.settle();
            self.pending = None;
            self.since.clear();
            self.shm = Some((serial, map, width, height, slot_bytes));
        }
    }

    /// A frame arrived: the newest of this poll is kept to be drawn (true: its slot is handed back once drawn), an
    /// older one only adds what changed in it.
    fn offer(&mut self, serial: u32, slot: u8, width: u32, height: u32, rects: &[proto::Rect], latest: bool) -> bool {
        let Some((s, _, w, h, _)) = self.shm.as_ref() else { return false };
        if *s != serial || *w != width || *h != height || slot as usize >= proto::SLOTS as usize {
            return false;
        }
        self.since.extend(rects.iter().copied().filter(|r| !r.is_empty()));
        if self.since.len() > 64 {
            let all = self.since.iter().fold(self.since[0], |a, r| a.union(*r));
            self.since = vec![all];
        }
        if !latest {
            return false;
        }
        if let Some((old_serial, old_slot, _, _)) = self.pending.replace((serial, slot, width, height)) {
            send(ToHost::FrameDone { view: self.id, serial: old_serial, slot: old_slot });
        }
        true
    }

    /// Draws what is waiting: a copy that finished goes into the picture, the newest frame starts on its way. Returns
    /// the slots to hand back, and whether this was the page's first picture.
    fn draw_frames(&mut self) -> (Vec<(u32, u8)>, bool) {
        let mut done = Vec::new();
        let first = !self.has_frame;
        if let Some(ack) = self.picture.pump() {
            done.push(ack);
            // The main thread's share: starting the copy, and putting it in.
            self.drawn(self.flight_ms + self.picture.last_ms);
        }
        if let Some((serial, slot, width, height)) = self.pending
            && let Some((s, map, w, h, slot_bytes)) = self.shm.as_ref()
            && *s == serial
            && (*w, *h) == (width, height)
        {
            let at = slot as usize * slot_bytes;
            let bytes = &map.bytes()[at..at + slot_bytes];
            match self.picture.draw(bytes, width, height, &self.since, (serial, slot)) {
                Drawn::Now => {
                    self.pending = None;
                    self.since.clear();
                    done.push((serial, slot));
                    self.frame_size = Vector2i::new(width as i32, height as i32);
                    self.drawn(self.picture.last_ms);
                }
                Drawn::Later => {
                    self.pending = None;
                    self.since.clear();
                    self.frame_size = Vector2i::new(width as i32, height as i32);
                    self.flight_ms = self.picture.last_ms;
                }
                Drawn::Busy => {}
            }
        }
        (done, first && self.has_frame)
    }

    /// A frame is in the picture; `ms` of the main thread it took (the mean of recent ones is `upload_ms`).
    fn drawn(&mut self, ms: f64) {
        self.has_frame = true;
        self.frames += 1;
        let now = Instant::now();
        self.frame_times.push_back(now);
        while self.frame_times.front().is_some_and(|t| now - *t > Duration::from_secs(1)) {
            self.frame_times.pop_front();
        }
        self.upload_ms = if self.frames == 1 { ms } else { self.upload_ms * 0.9 + ms * 0.1 };
        if self.frames > 3 {
            self.recent_ms.push_back(ms);
            if self.recent_ms.len() > 600 {
                self.recent_ms.pop_front();
            }
        }
    }

    fn prepare_speakers(&mut self) {
        let rate = self.audio_rate as f32;
        if let Some((l, r)) = self.speakers.as_mut() {
            for p in [l, r] {
                let mut generator = AudioStreamGenerator::new_gd();
                generator.set_mix_rate(rate);
                generator.set_buffer_length(AUDIO_MOST + 0.1);
                p.set_stream(&generator);
            }
        }
        if let Some(p) = self.stereo.as_mut() {
            let mut generator = AudioStreamGenerator::new_gd();
            generator.set_mix_rate(rate);
            generator.set_buffer_length(AUDIO_MOST + 0.1);
            p.set_stream(&generator);
        }
    }

    fn feed_audio(&mut self) {
        if self.audio_rate == 0 {
            return;
        }
        let rate = self.audio_rate as f32;
        // Too much queued: the game stalled; drop the oldest so sound and picture stay together.
        let most = (AUDIO_MOST * rate) as usize;
        if self.audio.len() > most {
            let extra = self.audio.len() - (AUDIO_AHEAD * rate) as usize;
            self.audio.drain(..extra);
            self.audio_dropped += extra as u64;
        }
        if self.stereo.is_some() {
            self.feed_stereo();
            return;
        }
        let Some((l, r)) = self.speakers.as_mut() else {
            self.audio.clear();
            return;
        };
        if !self.audio_playing {
            // Starts only once there is a little ahead, so the first frames don't run dry.
            if (self.audio.len() as f32) < AUDIO_AHEAD * rate * 0.5 {
                return;
            }
            l.play();
            r.play();
            self.audio_playing = true;
        }
        let (Some(pl), Some(pr)) = (l.get_stream_playback(), r.get_stream_playback()) else { return };
        let (Ok(mut pl), Ok(mut pr)) = (pl.try_cast::<AudioStreamGeneratorPlayback>(), pr.try_cast::<AudioStreamGeneratorPlayback>()) else { return };
        self.audio_skips = pl.get_skips() as i64;
        let room = pl.get_frames_available().min(pr.get_frames_available()).max(0) as usize;
        let n = room.min(self.audio.len());
        if n == 0 {
            return;
        }
        let mut left = PackedVector2Array::new();
        let mut right = PackedVector2Array::new();
        left.resize(n);
        right.resize(n);
        {
            let ls = left.as_mut_slice();
            let rs = right.as_mut_slice();
            for (i, s) in self.audio.drain(..n).enumerate() {
                ls[i] = Vector2::new(s[0], s[0]);
                rs[i] = Vector2::new(s[1], s[1]);
            }
        }
        pl.push_buffer(&left);
        pr.push_buffer(&right);
    }

    /// The one-player path of feed_audio: both channels into one generator.
    fn feed_stereo(&mut self) {
        let rate = self.audio_rate as f32;
        let Some(p) = self.stereo.as_mut() else { return };
        if !self.audio_playing {
            if (self.audio.len() as f32) < AUDIO_AHEAD * rate * 0.5 {
                return;
            }
            p.play();
            self.audio_playing = true;
        }
        let Some(playback) = p.get_stream_playback() else { return };
        let Ok(mut playback) = playback.try_cast::<AudioStreamGeneratorPlayback>() else { return };
        self.audio_skips = playback.get_skips() as i64;
        let n = (playback.get_frames_available().max(0) as usize).min(self.audio.len());
        if n == 0 {
            return;
        }
        let mut frames = PackedVector2Array::new();
        frames.resize(n);
        for (slot, s) in frames.as_mut_slice().iter_mut().zip(self.audio.drain(..n)) {
            *slot = Vector2::new(s[0], s[1]);
        }
        playback.push_buffer(&frames);
    }

    fn dispatch(mut gd: Gd<BrowserView>, m: ToClient) {
        use ToClient::*;
        match m {
            Address { url, .. } => {
                gd.bind_mut().url = url.clone();
                gd.emit_signal("address_changed", &[GString::from(url.as_str()).to_variant()]);
            }
            Title { title, .. } => {
                gd.bind_mut().title = title.clone();
                gd.emit_signal("title_changed", &[GString::from(title.as_str()).to_variant()]);
            }
            Loading { loading, back, forward, .. } => {
                {
                    let mut b = gd.bind_mut();
                    b.loading = loading;
                    b.can_back = back;
                    b.can_forward = forward;
                }
                gd.emit_signal("loading_changed", &[loading.to_variant()]);
            }
            Progress { progress, .. } => {
                gd.emit_signal("progress_changed", &[progress.to_variant()]);
            }
            LoadFailed { code, text, url, .. } => {
                gd.emit_signal("load_failed", &[code.to_variant(), GString::from(text.as_str()).to_variant(), GString::from(url.as_str()).to_variant()]);
            }
            Cursor { kind, .. } => {
                gd.bind_mut().cursor = kind as i64;
                gd.emit_signal("cursor_changed", &[(kind as i32).to_variant()]);
            }
            Closed { view } => {
                gd.bind_mut().closed = true;
                STATE.with(|s| s.borrow_mut().views.remove(&view));
                gd.emit_signal("closed", &[]);
            }
            Fullscreen { on, .. } => {
                gd.bind_mut().fullscreen = on;
                gd.emit_signal("fullscreen_changed", &[on.to_variant()]);
            }
            AudioStart { rate, .. } => {
                {
                    let mut b = gd.bind_mut();
                    let changed = b.audio_rate != rate;
                    b.audio_rate = rate;
                    b.audio.clear();
                    b.audio_playing = false;
                    if changed || b.speakers.is_some() || b.stereo.is_some() {
                        b.prepare_speakers();
                    }
                }
                gd.emit_signal("audio_changed", &[true.to_variant()]);
            }
            Audio { samples, .. } => {
                let mut b = gd.bind_mut();
                if b.audio_rate > 0 {
                    b.audio_received += (samples.len() / 2) as u64;
                    b.audio.extend(samples.chunks_exact(2).map(|c| [c[0], c[1]]));
                }
            }
            AudioStop { .. } => {
                gd.emit_signal("audio_changed", &[false.to_variant()]);
            }
            Crashed { reason, .. } => {
                gd.emit_signal("crashed", &[GString::from(reason.as_str()).to_variant()]);
            }
            PointerLock { locked, .. } => {
                gd.emit_signal("pointer_lock_changed", &[locked.to_variant()]);
            }
            Editing { on, .. } => {
                gd.bind_mut().editing = on;
                gd.emit_signal("editing_changed", &[on.to_variant()]);
            }
            Notice { text, .. } => {
                gd.emit_signal("notice", &[GString::from(text.as_str()).to_variant()]);
            }
            Clipboard { text, .. } => {
                gd.emit_signal("clipboard", &[GString::from(text.as_str()).to_variant()]);
            }
            Dialog { request, kind, origin, message, default_text, .. } => {
                gd.emit_signal(
                    "dialog_requested",
                    &[(request as i64).to_variant(), (kind as i32).to_variant(), GString::from(origin.as_str()).to_variant(), GString::from(message.as_str()).to_variant(), GString::from(default_text.as_str()).to_variant()],
                );
            }
            FileDialog { request, mode, title, default_path, filters, .. } => {
                let filters: PackedStringArray = filters.iter().map(|f| GString::from(f.as_str())).collect();
                gd.emit_signal(
                    "file_dialog_requested",
                    &[(request as i64).to_variant(), (mode as i32).to_variant(), GString::from(title.as_str()).to_variant(), GString::from(default_path.as_str()).to_variant(), filters.to_variant()],
                );
            }
            _ => {}
        }
    }
}

impl Drop for BrowserView {
    fn drop(&mut self) {
        // A page nobody holds any more is closed.
        if !self.closed {
            let id = self.id;
            STATE.with(|s| {
                if let Ok(mut s) = s.try_borrow_mut() {
                    s.views.remove(&id);
                    if let Some(e) = s.engine.as_ref() {
                        let _ = e.send(&ToHost::Close { view: id });
                    }
                }
            });
        }
    }
}

#[allow(dead_code)]
fn _object_is_used(_: Gd<Object>, _: Gd<RefCounted>) {}
