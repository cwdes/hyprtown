//! CEF's callbacks, each handed straight to `views` (UI thread) or, for audio, sent from the
//! audio thread itself. What a page may do beyond showing itself is decided here: pop-ups only
//! from a click, never a page of another scheme; camera, microphone, location, notifications and
//! the like are refused; downloads and file choosers wait for the person at the screen; a page's
//! "are you sure you want to leave?" never traps them.

use crate::outbox::Outbox;
use crate::views;
use agora_browser_protocol::{self as proto, Rect, ToClient, policy};
use cef::*;
use std::collections::HashMap;
use std::sync::{Arc, Mutex};

/// What the handlers share across threads.
pub struct Shared {
    pub out: Arc<Outbox>,
    pub cache_root: String,
    pub downloads: String,
    /// Where the agent screens' pages are (`policy::agent_pages_ok`), else "".
    pub agent_pages: String,
    /// CEF browser id -> view id, for the audio thread.
    pub audio_views: Mutex<HashMap<i32, u32>>,
    /// Channels of each browser's current audio stream.
    pub audio_channels: Mutex<HashMap<i32, i32>>,
}

impl Shared {
    pub fn new(out: Arc<Outbox>, cache_root: String, downloads: String, agent_pages: String) -> Arc<Shared> {
        let agent_pages = if policy::agent_pages_ok(&agent_pages) { agent_pages } else { String::new() };
        let shared = Arc::new(Shared { out, cache_root, downloads, agent_pages, audio_views: Mutex::new(HashMap::new()), audio_channels: Mutex::new(HashMap::new()) });
        *SHARED.lock().unwrap() = Some(shared.clone());
        shared
    }
}

static SHARED: Mutex<Option<Arc<Shared>>> = Mutex::new(None);

fn shared() -> Option<Arc<Shared>> {
    SHARED.lock().unwrap().clone()
}

/// Audio is asked of CEF at this rate; Godot resamples to its own mix rate.
pub const AUDIO_RATE: i32 = 48_000;

fn text(s: Option<&CefString>) -> String {
    s.map(|s| s.to_string()).unwrap_or_default()
}

pub fn client() -> Client {
    AgoraClient::new(
        AgoraRender::new(),
        AgoraDisplay::new(),
        AgoraLoad::new(),
        AgoraLifeSpan::new(),
        AgoraRequest::new(),
        AgoraAudio::new(),
        AgoraDialog::new(),
        AgoraJsDialog::new(),
        AgoraDownload::new(),
        AgoraPermission::new(),
        AgoraContextMenu::new(),
    )
}

wrap_client! {
    pub struct AgoraClient {
        render: RenderHandler,
        display: DisplayHandler,
        load: LoadHandler,
        life_span: LifeSpanHandler,
        request: RequestHandler,
        audio: AudioHandler,
        dialog: DialogHandler,
        jsdialog: JsdialogHandler,
        download: DownloadHandler,
        permission: PermissionHandler,
        context_menu: ContextMenuHandler,
    }
    impl Client {
        fn render_handler(&self) -> Option<RenderHandler> { Some(self.render.clone()) }
        fn display_handler(&self) -> Option<DisplayHandler> { Some(self.display.clone()) }
        fn load_handler(&self) -> Option<LoadHandler> { Some(self.load.clone()) }
        fn life_span_handler(&self) -> Option<LifeSpanHandler> { Some(self.life_span.clone()) }
        fn request_handler(&self) -> Option<RequestHandler> { Some(self.request.clone()) }
        fn audio_handler(&self) -> Option<AudioHandler> { Some(self.audio.clone()) }
        fn dialog_handler(&self) -> Option<DialogHandler> { Some(self.dialog.clone()) }
        fn jsdialog_handler(&self) -> Option<JsdialogHandler> { Some(self.jsdialog.clone()) }
        fn download_handler(&self) -> Option<DownloadHandler> { Some(self.download.clone()) }
        fn permission_handler(&self) -> Option<PermissionHandler> { Some(self.permission.clone()) }
        fn context_menu_handler(&self) -> Option<ContextMenuHandler> { Some(self.context_menu.clone()) }
        fn on_process_message_received(&self, browser: Option<&mut Browser>, frame: Option<&mut Frame>, _source_process: ProcessId, message: Option<&mut ProcessMessage>) -> ::std::os::raw::c_int {
            let (Some(b), Some(m)) = (browser, message) else { return 0 };
            let name = CefString::from(&m.name()).to_string();
            let on = m.argument_list().map(|a| a.size() > 0 && a.bool(0) == 1).unwrap_or(false);
            if name == crate::renderer::POINTER_LOCK_MESSAGE {
                views::pointer_lock(b, frame.map(|f| f.clone()), on);
                return 1;
            }
            if name == crate::renderer::EDITING_MESSAGE {
                let frame_id = frame.map(|f| CefString::from(&f.identifier()).to_string()).unwrap_or_default();
                views::editing(b, frame_id, on);
                return 1;
            }
            0
        }
    }
}

wrap_render_handler! {
    pub struct AgoraRender {}
    impl RenderHandler {
        fn view_rect(&self, browser: Option<&mut Browser>, rect: Option<&mut cef::Rect>) {
            if let Some(rect) = rect {
                let (w, h) = views::view_rect(browser.as_deref());
                rect.x = 0;
                rect.y = 0;
                rect.width = w;
                rect.height = h;
            }
        }

        fn screen_info(&self, browser: Option<&mut Browser>, screen_info: Option<&mut ScreenInfo>) -> ::std::os::raw::c_int {
            let Some(info) = screen_info else { return 0 };
            let (w, h) = views::view_rect(browser.as_deref());
            info.device_scale_factor = views::scale_of(browser.as_deref());
            info.depth = 24;
            info.depth_per_component = 8;
            info.rect = cef::Rect { x: 0, y: 0, width: w, height: h };
            info.available_rect = info.rect.clone();
            1
        }

        fn screen_point(&self, browser: Option<&mut Browser>, view_x: ::std::os::raw::c_int, view_y: ::std::os::raw::c_int, screen_x: Option<&mut ::std::os::raw::c_int>, screen_y: Option<&mut ::std::os::raw::c_int>) -> ::std::os::raw::c_int {
            if let (Some(x), Some(y)) = (screen_x, screen_y) {
                let (sx, sy) = views::screen_shift(browser.as_deref());
                *x = view_x + sx;
                *y = view_y + sy;
                return 1;
            }
            0
        }

        fn on_popup_show(&self, browser: Option<&mut Browser>, show: ::std::os::raw::c_int) {
            if let Some(b) = browser {
                views::on_popup_show(b, show != 0);
            }
        }

        fn on_popup_size(&self, browser: Option<&mut Browser>, rect: Option<&cef::Rect>) {
            if let (Some(b), Some(r)) = (browser, rect) {
                views::on_popup_size(b, Rect::new(r.x, r.y, r.width, r.height));
            }
        }

        fn on_text_selection_changed(&self, browser: Option<&mut Browser>, selected_text: Option<&CefString>, _selected_range: Option<&Range>) {
            if let Some(b) = browser {
                views::selection_changed(b, text(selected_text));
            }
        }

        fn on_paint(&self, browser: Option<&mut Browser>, type_: PaintElementType, dirty_rects: Option<&[cef::Rect]>, buffer: *const u8, width: ::std::os::raw::c_int, height: ::std::os::raw::c_int) {
            let Some(b) = browser else { return };
            if buffer.is_null() || width <= 0 || height <= 0 {
                return;
            }
            let pixels = unsafe { std::slice::from_raw_parts(buffer, width as usize * height as usize * 4) };
            let rects: Vec<Rect> = dirty_rects.unwrap_or(&[]).iter().map(|r| Rect::new(r.x, r.y, r.width, r.height)).collect();
            views::on_paint(b, type_ == PaintElementType::POPUP, &rects, pixels, width as u32, height as u32);
        }
    }
}

fn cursor_kind(t: CursorType) -> u8 {
    use proto::cursor::*;
    use sys::cef_cursor_type_t::*;
    match *t.as_ref() {
        CT_HAND => HAND,
        CT_IBEAM | CT_VERTICALTEXT => TEXT,
        CT_WAIT => WAIT,
        CT_PROGRESS => BUSY,
        CT_CROSS | CT_CELL => CROSS,
        CT_MOVE | CT_GRAB | CT_GRABBING | CT_MIDDLEPANNING => MOVE,
        CT_EASTRESIZE | CT_WESTRESIZE | CT_EASTWESTRESIZE | CT_COLUMNRESIZE => RESIZE_H,
        CT_NORTHRESIZE | CT_SOUTHRESIZE | CT_NORTHSOUTHRESIZE | CT_ROWRESIZE => RESIZE_V,
        CT_NOTALLOWED | CT_NODROP => FORBIDDEN,
        CT_HELP => HELP,
        CT_NONE => NONE,
        CT_DND_MOVE | CT_DND_COPY | CT_DND_LINK => DRAG,
        _ => ARROW,
    }
}

wrap_display_handler! {
    pub struct AgoraDisplay {}
    impl DisplayHandler {
        fn on_address_change(&self, browser: Option<&mut Browser>, frame: Option<&mut Frame>, url: Option<&CefString>) {
            let (Some(b), Some(f)) = (browser, frame) else { return };
            if f.is_main() == 1 {
                let url = text(url);
                views::notify(b, |view| ToClient::Address { view, url });
            }
        }
        fn on_title_change(&self, browser: Option<&mut Browser>, title: Option<&CefString>) {
            let Some(b) = browser else { return };
            let title = text(title);
            views::notify(b, |view| ToClient::Title { view, title });
        }
        fn on_fullscreen_mode_change(&self, browser: Option<&mut Browser>, fullscreen: ::std::os::raw::c_int) {
            let Some(b) = browser else { return };
            views::notify(b, |view| ToClient::Fullscreen { view, on: fullscreen != 0 });
        }
        fn on_loading_progress_change(&self, browser: Option<&mut Browser>, progress: f64) {
            let Some(b) = browser else { return };
            views::notify(b, |view| ToClient::Progress { view, progress: progress as f32 });
        }
        fn on_cursor_change(&self, browser: Option<&mut Browser>, _cursor: ::std::os::raw::c_ulong, type_: CursorType, _custom: Option<&CursorInfo>) -> ::std::os::raw::c_int {
            if let Some(b) = browser {
                let kind = cursor_kind(type_);
                views::notify(b, |view| ToClient::Cursor { view, kind });
            }
            1
        }
        fn on_console_message(&self, _browser: Option<&mut Browser>, _level: LogSeverity, _message: Option<&CefString>, _source: Option<&CefString>, _line: ::std::os::raw::c_int) -> ::std::os::raw::c_int {
            // What pages log stays in the page: nothing of what was browsed reaches a log.
            1
        }
    }
}

wrap_load_handler! {
    pub struct AgoraLoad {}
    impl LoadHandler {
        fn on_load_start(&self, browser: Option<&mut Browser>, frame: Option<&mut Frame>, _transition_type: TransitionType) {
            // A new document in the main frame (not a same-page navigation, which keeps its focus).
            if let (Some(b), Some(f)) = (browser, frame)
                && f.is_main() == 1
            {
                views::editing_reset(b);
            }
        }
        fn on_loading_state_change(&self, browser: Option<&mut Browser>, is_loading: ::std::os::raw::c_int, can_go_back: ::std::os::raw::c_int, can_go_forward: ::std::os::raw::c_int) {
            let Some(b) = browser else { return };
            views::notify(b, |view| ToClient::Loading { view, loading: is_loading != 0, back: can_go_back != 0, forward: can_go_forward != 0 });
        }
        fn on_load_error(&self, browser: Option<&mut Browser>, frame: Option<&mut Frame>, error_code: Errorcode, error_text: Option<&CefString>, failed_url: Option<&CefString>) {
            let (Some(b), Some(f)) = (browser, frame) else { return };
            let code = *error_code.as_ref() as i32;
            // -3 is ERR_ABORTED: a navigation replaced by another (or a download), not a failure.
            if f.is_main() != 1 || code == -3 {
                return;
            }
            let (text, url) = (text(error_text), text(failed_url));
            views::notify(b, |view| ToClient::LoadFailed { view, code, text, url });
        }
    }
}

fn disposition_foreground(d: WindowOpenDisposition) -> bool {
    d != WindowOpenDisposition::NEW_BACKGROUND_TAB
}

wrap_life_span_handler! {
    pub struct AgoraLifeSpan {}
    impl LifeSpanHandler {
        fn on_before_popup(&self, browser: Option<&mut Browser>, _frame: Option<&mut Frame>, _popup_id: ::std::os::raw::c_int, target_url: Option<&CefString>, _target_frame_name: Option<&CefString>, target_disposition: WindowOpenDisposition, user_gesture: ::std::os::raw::c_int, _popup_features: Option<&PopupFeatures>, window_info: Option<&mut WindowInfo>, client: Option<&mut Option<Client>>, settings: Option<&mut BrowserSettings>, _extra_info: Option<&mut Option<DictionaryValue>>, _no_javascript_access: Option<&mut ::std::os::raw::c_int>) -> ::std::os::raw::c_int {
            let Some(opener) = browser else { return 1 };
            let url = text(target_url);
            let Some(fps) = views::before_popup(opener, &url, disposition_foreground(target_disposition), user_gesture != 0) else { return 1 };
            // A page's new window or tab becomes another view on the same screen, drawn the same way.
            if let Some(info) = window_info {
                info.windowless_rendering_enabled = 1;
                info.shared_texture_enabled = 0;
                info.external_begin_frame_enabled = 0;
            }
            if let Some(client) = client {
                *client = Some(self::client());
            }
            if let Some(settings) = settings {
                settings.windowless_frame_rate = fps as i32;
                settings.background_color = 0xFF000000;
            }
            0
        }
        fn on_before_popup_aborted(&self, _browser: Option<&mut Browser>, _popup_id: ::std::os::raw::c_int) {
            views::popup_aborted();
        }
        fn on_after_created(&self, browser: Option<&mut Browser>) {
            if let Some(b) = browser {
                views::after_created(b);
            }
        }
        fn do_close(&self, _browser: Option<&mut Browser>) -> ::std::os::raw::c_int {
            0
        }
        fn on_before_close(&self, browser: Option<&mut Browser>) {
            if let Some(b) = browser {
                views::before_close(b);
            }
        }
    }
}

/// Top-level pages may be web pages (and the blank page, and Chromium's own error page); a
/// page that tries to go anywhere else (a file, Chromium's settings) is stopped.
fn navigable(url: &str) -> bool {
    let lower = url.to_ascii_lowercase();
    ["http:", "https:", "about:blank", "about:srcdoc", "blob:", "data:", "chrome-error:"].iter().any(|p| lower.starts_with(p))
}

wrap_request_handler! {
    pub struct AgoraRequest {}
    impl RequestHandler {
        fn on_before_browse(&self, browser: Option<&mut Browser>, frame: Option<&mut Frame>, request: Option<&mut Request>, _user_gesture: ::std::os::raw::c_int, _is_redirect: ::std::os::raw::c_int) -> ::std::os::raw::c_int {
            let (Some(b), Some(f), Some(r)) = (browser, frame, request) else { return 0 };
            let url = CefString::from(&r.url()).to_string();
            if f.is_main() == 1 && !navigable(&url) {
                views::notify(b, |view| ToClient::Notice { view, text: "Only web pages open here.".into() });
                return 1;
            }
            // Whose page it is decides where it may go (policy.rs): an agent screen only to the agent
            // pages, the owner's never there. In any frame, not only the top.
            let profile = views::profile_of(b);
            if !views::may_load(&profile, &url) && !url.starts_with("chrome-error:") {
                views::notify(b, |view| ToClient::Notice { view, text: views::refusal(&profile).into() });
                return 1;
            }
            0
        }
        fn on_render_process_terminated(&self, browser: Option<&mut Browser>, status: TerminationStatus, _error_code: ::std::os::raw::c_int, _error_string: Option<&CefString>) {
            let Some(b) = browser else { return };
            use sys::cef_termination_status_t::*;
            let reason = match *status.as_ref() {
                TS_PROCESS_OOM => "The page ran out of memory.",
                TS_PROCESS_WAS_KILLED => "The page was stopped.",
                TS_LAUNCH_FAILED => "The page's process could not start.",
                _ => "The page crashed.",
            }
            .to_string();
            views::editing_reset(b);
            views::notify(b, |view| ToClient::Crashed { view, reason });
        }
    }
}

wrap_audio_handler! {
    pub struct AgoraAudio {}
    impl AudioHandler {
        fn audio_parameters(&self, _browser: Option<&mut Browser>, params: Option<&mut AudioParameters>) -> ::std::os::raw::c_int {
            if let Some(p) = params {
                p.sample_rate = AUDIO_RATE;
                p.channel_layout = ChannelLayout::LAYOUT_STEREO;
                // About 10 ms a packet: little latency, few messages.
                p.frames_per_buffer = 480;
            }
            1
        }
        fn on_audio_stream_started(&self, browser: Option<&mut Browser>, params: Option<&AudioParameters>, channels: ::std::os::raw::c_int) {
            let (Some(b), Some(s)) = (browser, shared()) else { return };
            let id = b.identifier();
            let Some(view) = s.audio_views.lock().unwrap().get(&id).copied() else { return };
            s.audio_channels.lock().unwrap().insert(id, channels);
            let rate = params.map(|p| p.sample_rate).unwrap_or(AUDIO_RATE).max(1) as u32;
            s.out.send(&ToClient::AudioStart { view, rate, channels: channels.clamp(0, 255) as u8 }, None);
        }
        fn on_audio_stream_packet(&self, browser: Option<&mut Browser>, data: *mut *const f32, frames: ::std::os::raw::c_int, _pts: i64) {
            let (Some(b), Some(s)) = (browser, shared()) else { return };
            if data.is_null() || frames <= 0 {
                return;
            }
            let id = b.identifier();
            let Some(view) = s.audio_views.lock().unwrap().get(&id).copied() else { return };
            let channels = s.audio_channels.lock().unwrap().get(&id).copied().unwrap_or(2).max(1) as usize;
            let frames = frames as usize;
            let planes = unsafe { std::slice::from_raw_parts(data, channels) };
            let left = unsafe { std::slice::from_raw_parts(planes[0], frames) };
            let right = if channels > 1 { unsafe { std::slice::from_raw_parts(planes[1], frames) } } else { left };
            let mut samples = Vec::with_capacity(frames * 2);
            for i in 0..frames {
                samples.push(left[i]);
                samples.push(right[i]);
            }
            s.out.send_now(&ToClient::Audio { view, samples });
        }
        fn on_audio_stream_stopped(&self, browser: Option<&mut Browser>) {
            let (Some(b), Some(s)) = (browser, shared()) else { return };
            let Some(view) = s.audio_views.lock().unwrap().get(&b.identifier()).copied() else { return };
            s.out.send(&ToClient::AudioStop { view }, None);
        }
        fn on_audio_stream_error(&self, browser: Option<&mut Browser>, _message: Option<&CefString>) {
            let (Some(b), Some(s)) = (browser, shared()) else { return };
            let Some(view) = s.audio_views.lock().unwrap().get(&b.identifier()).copied() else { return };
            s.out.send(&ToClient::AudioStop { view }, None);
        }
    }
}

wrap_dialog_handler! {
    pub struct AgoraDialog {}
    impl DialogHandler {
        fn on_file_dialog(&self, browser: Option<&mut Browser>, mode: FileDialogMode, title: Option<&CefString>, default_file_path: Option<&CefString>, accept_filters: Option<&mut CefStringList>, _accept_extensions: Option<&mut CefStringList>, _accept_descriptions: Option<&mut CefStringList>, callback: Option<&mut FileDialogCallback>) -> ::std::os::raw::c_int {
            let (Some(b), Some(cb)) = (browser, callback) else { return 0 };
            if policy::confined(&views::profile_of(b)) {
                cb.cancel();
                return 1;
            }
            let mode = if mode == FileDialogMode::OPEN_MULTIPLE {
                proto::file_mode::OPEN_MULTIPLE
            } else if mode == FileDialogMode::OPEN_FOLDER {
                proto::file_mode::OPEN_FOLDER
            } else if mode == FileDialogMode::SAVE {
                proto::file_mode::SAVE
            } else {
                proto::file_mode::OPEN
            };
            let filters: Vec<String> = accept_filters.map(|l| std::mem::take(l).into_iter().collect()).unwrap_or_default();
            views::file_dialog(b, mode, text(title), text(default_file_path), filters, cb.clone()) as i32
        }
    }
}

wrap_jsdialog_handler! {
    pub struct AgoraJsDialog {}
    impl JsdialogHandler {
        fn on_jsdialog(&self, browser: Option<&mut Browser>, origin_url: Option<&CefString>, dialog_type: JsdialogType, message_text: Option<&CefString>, default_prompt_text: Option<&CefString>, callback: Option<&mut JsdialogCallback>, suppress_message: Option<&mut ::std::os::raw::c_int>) -> ::std::os::raw::c_int {
            let (Some(b), Some(cb)) = (browser, callback) else {
                if let Some(s) = suppress_message { *s = 1; }
                return 0;
            };
            let kind = if dialog_type == JsdialogType::CONFIRM { 1 } else if dialog_type == JsdialogType::PROMPT { 2 } else { 0 };
            views::js_dialog(b, kind, text(origin_url), text(message_text), text(default_prompt_text), cb.clone()) as i32
        }
        fn on_before_unload_dialog(&self, _browser: Option<&mut Browser>, _message_text: Option<&CefString>, _is_reload: ::std::os::raw::c_int, callback: Option<&mut JsdialogCallback>) -> ::std::os::raw::c_int {
            // "Leave site?": the person at the screen already chose to leave.
            if let Some(cb) = callback {
                cb.cont(1, None);
            }
            1
        }
    }
}

wrap_download_handler! {
    pub struct AgoraDownload {}
    impl DownloadHandler {
        fn can_download(&self, browser: Option<&mut Browser>, _url: Option<&CefString>, _request_method: Option<&CefString>) -> ::std::os::raw::c_int {
            // An agent screen or a preview downloads nothing.
            match browser {
                Some(b) => (!policy::confined(&views::profile_of(b))) as i32,
                None => 0,
            }
        }
        fn on_before_download(&self, browser: Option<&mut Browser>, download_item: Option<&mut DownloadItem>, suggested_name: Option<&CefString>, callback: Option<&mut BeforeDownloadCallback>) -> ::std::os::raw::c_int {
            let (Some(b), Some(item), Some(cb)) = (browser, download_item, callback) else { return 0 };
            let mime = CefString::from(&item.mime_type()).to_string();
            views::download_asked(b, item.id(), text(suggested_name), item.total_bytes(), mime, cb.clone()) as i32
        }
        fn on_download_updated(&self, _browser: Option<&mut Browser>, download_item: Option<&mut DownloadItem>, callback: Option<&mut DownloadItemCallback>) {
            let Some(item) = download_item else { return };
            let done = item.is_complete() == 1;
            let failed = item.is_canceled() == 1 || item.is_interrupted() == 1;
            let path = CefString::from(&item.full_path()).to_string();
            if path.is_empty() && !done && !failed {
                return; // not yet accepted
            }
            views::download_updated(item.id(), item.received_bytes(), item.total_bytes(), done, failed, path, callback.map(|c| c.clone()));
        }
    }
}

wrap_permission_handler! {
    pub struct AgoraPermission {}
    impl PermissionHandler {
        fn on_request_media_access_permission(&self, browser: Option<&mut Browser>, _frame: Option<&mut Frame>, requesting_origin: Option<&CefString>, _requested_permissions: u32, callback: Option<&mut MediaAccessCallback>) -> ::std::os::raw::c_int {
            if let Some(cb) = callback {
                cb.cancel();
            }
            if let Some(b) = browser {
                let origin = text(requesting_origin);
                views::notify(b, |view| ToClient::Notice { view, text: format!("{origin} asked for the camera or microphone; this browser gives pages neither.") });
            }
            1
        }
        fn on_show_permission_prompt(&self, browser: Option<&mut Browser>, _prompt_id: u64, requesting_origin: Option<&CefString>, _requested_permissions: u32, callback: Option<&mut PermissionPromptCallback>) -> ::std::os::raw::c_int {
            if let Some(cb) = callback {
                cb.cont(PermissionRequestResult::DENY);
            }
            if let Some(b) = browser {
                let origin = text(requesting_origin);
                views::notify(b, |view| ToClient::Notice { view, text: format!("{origin} asked for a permission (location, notifications or the like); this browser doesn't give it.") });
            }
            1
        }
    }
}

wrap_request_context_handler! {
    pub struct AgoraContextHandler {
        profile: String,
        guard: ResourceRequestHandler,
    }
    impl RequestContextHandler {
        fn on_request_context_initialized(&self, _request_context: Option<&mut RequestContext>) {
            views::context_ready(&self.profile);
        }
        fn resource_request_handler(&self, _browser: Option<&mut Browser>, _frame: Option<&mut Frame>, _request: Option<&mut Request>, _is_navigation: ::std::os::raw::c_int, _is_download: ::std::os::raw::c_int, _request_initiator: Option<&CefString>, _disable_default_handling: Option<&mut ::std::os::raw::c_int>) -> Option<ResourceRequestHandler> {
            // Every request a page of this profile makes passes the profile's guard.
            Some(self.guard.clone())
        }
    }
}

/// A profile's request context handler. Its guard (policy.rs) sees every request of the
/// profile, on CEF's IO thread: the profile and the agent pages are its own copies, so it needs
/// nothing from the UI thread's state.
pub fn context_handler(profile: String, agent_pages: String) -> RequestContextHandler {
    let guard = AgoraResourceGuard::new(profile.clone(), agent_pages);
    AgoraContextHandler::new(profile, guard)
}

wrap_resource_request_handler! {
    pub struct AgoraResourceGuard {
        profile: String,
        agent_pages: String,
    }
    impl ResourceRequestHandler {
        fn on_before_resource_load(&self, _browser: Option<&mut Browser>, _frame: Option<&mut Frame>, request: Option<&mut Request>, _callback: Option<&mut Callback>) -> ReturnValue {
            let Some(r) = request else { return ReturnValue::CANCEL };
            let url = CefString::from(&r.url()).to_string();
            if policy::may_load(&self.profile, &url, &self.agent_pages) {
                ReturnValue::CONTINUE
            } else {
                ReturnValue::CANCEL
            }
        }
        fn on_resource_redirect(&self, _browser: Option<&mut Browser>, _frame: Option<&mut Frame>, _request: Option<&mut Request>, _response: Option<&mut Response>, new_url: Option<&mut CefString>) {
            // A redirect somewhere the profile may not go goes nowhere instead.
            if let Some(u) = new_url {
                let target = u.to_string();
                if !policy::may_load(&self.profile, &target, &self.agent_pages) {
                    u.try_set("about:blank");
                }
            }
        }
    }
}

wrap_context_menu_handler! {
    pub struct AgoraContextMenu {}
    impl ContextMenuHandler {
        fn on_before_context_menu(&self, _browser: Option<&mut Browser>, _frame: Option<&mut Frame>, _params: Option<&mut ContextMenuParams>, model: Option<&mut MenuModel>) {
            // No native menu over the world: right-click is the page's (games use it).
            if let Some(m) = model {
                m.clear();
            }
        }
    }
}
