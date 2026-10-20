//! The messages between the game (the `agora_browser` GDExtension) and the browser host
//! (`agora-browser-host`, which runs CEF). One message is one datagram on a `SOCK_SEQPACKET`
//! socket pair the game makes and hands the host as descriptor 3: no port, no path on disk, so
//! no other program can reach the browser. Pixels do not travel here: each view's frames are
//! written into shared memory (a memfd passed once with `Surface`), and `Frame` only says which
//! slot is ready and what changed.
//!
//! The encoding is deliberately small and explicit (a tag byte, then fields little-endian,
//! strings as a u32 length and UTF-8), with no dependencies, and every message round-trips in
//! the tests below. A message that does not decode is dropped by the receiver, never guessed at.

pub mod keys;
pub mod address;
pub mod policy;
pub mod transport;

/// Bumped whenever a message changes shape; the host refuses a game that speaks another.
pub const VERSION: u32 = 3;

/// Views the host opens itself (a page's new window or tab) take ids from here up; the game's
/// own ids stay below.
pub const HOST_VIEW_BASE: u32 = 1 << 30;

/// Each view's shared memory holds this many frame slots: one the game may be reading while
/// the host writes the next.
pub const SLOTS: u8 = 2;

/// Largest page the host will draw, in device pixels per side (a 4K screen).
pub const MAX_SIDE: u32 = 3840;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct Rect {
    pub x: i32,
    pub y: i32,
    pub w: i32,
    pub h: i32,
}

impl Rect {
    pub fn new(x: i32, y: i32, w: i32, h: i32) -> Self {
        Rect { x, y, w, h }
    }
    /// This rectangle cut to `0..width` by `0..height`; empty if nothing is left.
    pub fn clamp(self, width: i32, height: i32) -> Rect {
        let x0 = self.x.clamp(0, width);
        let y0 = self.y.clamp(0, height);
        let x1 = (self.x.saturating_add(self.w)).clamp(0, width);
        let y1 = (self.y.saturating_add(self.h)).clamp(0, height);
        Rect { x: x0, y: y0, w: (x1 - x0).max(0), h: (y1 - y0).max(0) }
    }
    pub fn is_empty(&self) -> bool {
        self.w <= 0 || self.h <= 0
    }
    pub fn area(&self) -> i64 {
        if self.is_empty() { 0 } else { self.w as i64 * self.h as i64 }
    }
    pub fn union(self, other: Rect) -> Rect {
        if self.is_empty() {
            return other;
        }
        if other.is_empty() {
            return self;
        }
        let x0 = self.x.min(other.x);
        let y0 = self.y.min(other.y);
        let x1 = (self.x + self.w).max(other.x + other.w);
        let y1 = (self.y + self.h).max(other.y + other.h);
        Rect { x: x0, y: y0, w: x1 - x0, h: y1 - y0 }
    }
}

/// Mouse buttons as CEF numbers them.
pub mod button {
    pub const LEFT: u8 = 0;
    pub const MIDDLE: u8 = 1;
    pub const RIGHT: u8 = 2;
}

/// Key event kinds as CEF numbers them (`cef_key_event_type_t`).
pub mod key_kind {
    pub const RAWKEYDOWN: u8 = 0;
    pub const KEYDOWN: u8 = 1;
    pub const KEYUP: u8 = 2;
    pub const CHAR: u8 = 3;
}

/// CEF's event flags (`cef_event_flags_t`), as the game sets them on input.
pub mod flags {
    pub const CAPS_LOCK: u32 = 1 << 0;
    pub const SHIFT: u32 = 1 << 1;
    pub const CONTROL: u32 = 1 << 2;
    pub const ALT: u32 = 1 << 3;
    pub const LEFT_MOUSE: u32 = 1 << 4;
    pub const MIDDLE_MOUSE: u32 = 1 << 5;
    pub const RIGHT_MOUSE: u32 = 1 << 6;
    pub const COMMAND: u32 = 1 << 7;
    pub const NUM_LOCK: u32 = 1 << 8;
    pub const IS_KEY_PAD: u32 = 1 << 9;
    pub const IS_LEFT: u32 = 1 << 10;
    pub const IS_RIGHT: u32 = 1 << 11;
    pub const ALTGR: u32 = 1 << 12;
    pub const IS_REPEAT: u32 = 1 << 13;
}

/// Editing commands the game's chrome may send (the page's own Ctrl+C and the like also work
/// as keys; these are for menus and buttons).
pub mod edit {
    pub const UNDO: u8 = 0;
    pub const REDO: u8 = 1;
    pub const CUT: u8 = 2;
    pub const COPY: u8 = 3;
    pub const PASTE: u8 = 4;
    pub const SELECT_ALL: u8 = 5;
    pub const DELETE: u8 = 6;
}

/// What a file chooser asks for (`cef_file_dialog_mode_t`'s base values).
pub mod file_mode {
    pub const OPEN: u8 = 0;
    pub const OPEN_MULTIPLE: u8 = 1;
    pub const OPEN_FOLDER: u8 = 2;
    pub const SAVE: u8 = 3;
}

/// The pointer's shape, reduced from CEF's long list to what a game cursor can show.
pub mod cursor {
    pub const ARROW: u8 = 0;
    pub const HAND: u8 = 1;
    pub const TEXT: u8 = 2;
    pub const WAIT: u8 = 3;
    pub const CROSS: u8 = 4;
    pub const MOVE: u8 = 5;
    pub const RESIZE_H: u8 = 6;
    pub const RESIZE_V: u8 = 7;
    pub const FORBIDDEN: u8 = 8;
    pub const HELP: u8 = 9;
    pub const NONE: u8 = 10;
    pub const BUSY: u8 = 11;
    pub const DRAG: u8 = 12;
}

#[derive(Debug, Clone, PartialEq)]
pub enum ToHost {
    /// The first message. `cache_root` holds every profile; `downloads` is where saved files go;
    /// `agent_pages` is where the agent screens' pages are (`policy::agent_pages_ok`, else "":
    /// then an agent profile loads nothing, and the owner's is kept from nothing).
    Hello { version: u32, cache_root: String, downloads: String, locale: String, agent_pages: String },
    /// Opens a page in a new view of `profile` (a folder name under the cache root).
    Open { view: u32, profile: String, url: String, width: u32, height: u32, scale: f32, fps: u32 },
    Close { view: u32 },
    Resize { view: u32, width: u32, height: u32, scale: f32 },
    Navigate { view: u32, url: String },
    Back { view: u32 },
    Forward { view: u32 },
    Reload { view: u32, ignore_cache: bool },
    Stop { view: u32 },
    /// A hidden view paints nothing (its page still runs and plays).
    Hidden { view: u32, hidden: bool },
    Focus { view: u32, focused: bool },
    FrameRate { view: u32, fps: u32 },
    MouseMove { view: u32, x: i32, y: i32, modifiers: u32, leave: bool },
    MouseButton { view: u32, x: i32, y: i32, modifiers: u32, button: u8, up: bool, clicks: u8 },
    Wheel { view: u32, x: i32, y: i32, modifiers: u32, dx: i32, dy: i32 },
    Key { view: u32, kind: u8, modifiers: u32, windows_code: i32, native_code: i32, character: u16, unmodified: u16 },
    /// Text from an input method, committed as typed.
    Text { view: u32, text: String },
    Edit { view: u32, command: u8 },
    /// The game has uploaded `slot`; the host may write it again.
    FrameDone { view: u32, serial: u32, slot: u8 },
    /// The answer to `FileDialog`: no paths means cancelled.
    FilesChosen { request: u32, paths: Vec<String> },
    /// The answer to `DownloadAsk`.
    DownloadAnswer { download: u32, accept: bool },
    DownloadCancel { download: u32 },
    Mute { view: u32, muted: bool },
    Zoom { view: u32, level: f64 },
    /// Leaves the page's fullscreen (the game's Esc while a page is fullscreen).
    ExitFullscreen { view: u32 },
    /// Relative mouse movement while the page holds the pointer lock.
    MouseDelta { view: u32, dx: i32, dy: i32, modifiers: u32 },
    /// The answer to `Dialog`: OK (with the prompt's text) or Cancel.
    DialogAnswer { request: u32, ok: bool, text: String },
    /// Takes the pointer back from a page that holds it (the game's Esc, or leaving the screen).
    ReleasePointer { view: u32 },
    Shutdown,
}

#[derive(Debug, Clone, PartialEq)]
pub enum ToClient {
    Ready { version: u32, chromium: String },
    /// A view's shared memory (its descriptor rides along with this message): `SLOTS` frames of
    /// `width * height * 4` bytes (RGBA, rows packed), slot `i` at `i * slot_bytes`.
    Surface { view: u32, serial: u32, width: u32, height: u32, slot_bytes: u64 },
    /// Slot `slot` holds the page as of now; `rects` is what changed since the frame before.
    Frame { view: u32, serial: u32, slot: u8, width: u32, height: u32, rects: Vec<Rect> },
    Cursor { view: u32, kind: u8 },
    Address { view: u32, url: String },
    Title { view: u32, title: String },
    Loading { view: u32, loading: bool, back: bool, forward: bool },
    Progress { view: u32, progress: f32 },
    LoadFailed { view: u32, code: i32, text: String, url: String },
    /// The page opened a new window or tab: the host made it view `view`.
    Popup { view: u32, opener: u32, url: String, foreground: bool },
    Closed { view: u32 },
    Fullscreen { view: u32, on: bool },
    AudioStart { view: u32, rate: u32, channels: u8 },
    /// Interleaved stereo samples (left, right, left, ...).
    Audio { view: u32, samples: Vec<f32> },
    AudioStop { view: u32 },
    FileDialog { view: u32, request: u32, mode: u8, title: String, default_path: String, filters: Vec<String> },
    DownloadAsk { view: u32, download: u32, name: String, size: i64, mime: String },
    DownloadState { download: u32, received: i64, total: i64, done: bool, failed: bool, path: String },
    Crashed { view: u32, reason: String },
    PointerLock { view: u32, locked: bool },
    Notice { view: u32, text: String },
    Log { text: String },
    /// A page's alert (0), confirm (1) or prompt (2), waiting for `DialogAnswer`.
    Dialog { view: u32, request: u32, kind: u8, origin: String, message: String, default_text: String },
    /// The page's selection, copied (Ctrl+C or X): for the game's clipboard.
    Clipboard { view: u32, text: String },
    /// A text field (an input, a text area, anything editable) in the page has the keyboard, or no longer has it:
    /// the game's own keys (the screen key) are typed there meanwhile.
    Editing { view: u32, on: bool },
}

// ---------------------------------------------------------------------------------------------
// Encoding

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DecodeError(pub &'static str);

#[derive(Default)]
pub struct Writer {
    pub buf: Vec<u8>,
}

impl Writer {
    pub fn new(tag: u8) -> Self {
        Writer { buf: vec![tag] }
    }
    pub fn u8(&mut self, v: u8) -> &mut Self {
        self.buf.push(v);
        self
    }
    pub fn bool(&mut self, v: bool) -> &mut Self {
        self.u8(v as u8)
    }
    pub fn u16(&mut self, v: u16) -> &mut Self {
        self.buf.extend_from_slice(&v.to_le_bytes());
        self
    }
    pub fn u32(&mut self, v: u32) -> &mut Self {
        self.buf.extend_from_slice(&v.to_le_bytes());
        self
    }
    pub fn i32(&mut self, v: i32) -> &mut Self {
        self.buf.extend_from_slice(&v.to_le_bytes());
        self
    }
    pub fn u64(&mut self, v: u64) -> &mut Self {
        self.buf.extend_from_slice(&v.to_le_bytes());
        self
    }
    pub fn i64(&mut self, v: i64) -> &mut Self {
        self.buf.extend_from_slice(&v.to_le_bytes());
        self
    }
    pub fn f32(&mut self, v: f32) -> &mut Self {
        self.buf.extend_from_slice(&v.to_le_bytes());
        self
    }
    pub fn f64(&mut self, v: f64) -> &mut Self {
        self.buf.extend_from_slice(&v.to_le_bytes());
        self
    }
    pub fn str(&mut self, v: &str) -> &mut Self {
        self.u32(v.len() as u32);
        self.buf.extend_from_slice(v.as_bytes());
        self
    }
    pub fn strs(&mut self, v: &[String]) -> &mut Self {
        self.u32(v.len() as u32);
        for s in v {
            self.str(s);
        }
        self
    }
    pub fn rects(&mut self, v: &[Rect]) -> &mut Self {
        self.u32(v.len() as u32);
        for r in v {
            self.i32(r.x).i32(r.y).i32(r.w).i32(r.h);
        }
        self
    }
    pub fn f32s(&mut self, v: &[f32]) -> &mut Self {
        self.u32(v.len() as u32);
        for s in v {
            self.buf.extend_from_slice(&s.to_le_bytes());
        }
        self
    }
    pub fn finish(&mut self) -> Vec<u8> {
        std::mem::take(&mut self.buf)
    }
}

pub struct Reader<'a> {
    data: &'a [u8],
    at: usize,
}

/// Longest string or list a message may carry (a URL, a title, a path list).
const MAX_LEN: usize = 1 << 20;

impl<'a> Reader<'a> {
    pub fn new(data: &'a [u8]) -> Self {
        Reader { data, at: 0 }
    }
    fn take(&mut self, n: usize) -> Result<&'a [u8], DecodeError> {
        if self.at + n > self.data.len() {
            return Err(DecodeError("short message"));
        }
        let out = &self.data[self.at..self.at + n];
        self.at += n;
        Ok(out)
    }
    pub fn u8(&mut self) -> Result<u8, DecodeError> {
        Ok(self.take(1)?[0])
    }
    pub fn bool(&mut self) -> Result<bool, DecodeError> {
        match self.u8()? {
            0 => Ok(false),
            1 => Ok(true),
            _ => Err(DecodeError("bad bool")),
        }
    }
    pub fn u16(&mut self) -> Result<u16, DecodeError> {
        Ok(u16::from_le_bytes(self.take(2)?.try_into().unwrap()))
    }
    pub fn u32(&mut self) -> Result<u32, DecodeError> {
        Ok(u32::from_le_bytes(self.take(4)?.try_into().unwrap()))
    }
    pub fn i32(&mut self) -> Result<i32, DecodeError> {
        Ok(i32::from_le_bytes(self.take(4)?.try_into().unwrap()))
    }
    pub fn u64(&mut self) -> Result<u64, DecodeError> {
        Ok(u64::from_le_bytes(self.take(8)?.try_into().unwrap()))
    }
    pub fn i64(&mut self) -> Result<i64, DecodeError> {
        Ok(i64::from_le_bytes(self.take(8)?.try_into().unwrap()))
    }
    pub fn f32(&mut self) -> Result<f32, DecodeError> {
        let v = f32::from_le_bytes(self.take(4)?.try_into().unwrap());
        if v.is_finite() { Ok(v) } else { Err(DecodeError("not finite")) }
    }
    pub fn f64(&mut self) -> Result<f64, DecodeError> {
        let v = f64::from_le_bytes(self.take(8)?.try_into().unwrap());
        if v.is_finite() { Ok(v) } else { Err(DecodeError("not finite")) }
    }
    fn len(&mut self) -> Result<usize, DecodeError> {
        let n = self.u32()? as usize;
        if n > MAX_LEN {
            return Err(DecodeError("too long"));
        }
        Ok(n)
    }
    pub fn str(&mut self) -> Result<String, DecodeError> {
        let n = self.len()?;
        String::from_utf8(self.take(n)?.to_vec()).map_err(|_| DecodeError("not utf-8"))
    }
    pub fn strs(&mut self) -> Result<Vec<String>, DecodeError> {
        let n = self.len()?;
        (0..n).map(|_| self.str()).collect()
    }
    pub fn rects(&mut self) -> Result<Vec<Rect>, DecodeError> {
        let n = self.len()?;
        (0..n).map(|_| Ok(Rect::new(self.i32()?, self.i32()?, self.i32()?, self.i32()?))).collect()
    }
    pub fn f32s(&mut self) -> Result<Vec<f32>, DecodeError> {
        let n = self.len()?;
        let bytes = self.take(n * 4)?;
        Ok(bytes.chunks_exact(4).map(|c| f32::from_le_bytes(c.try_into().unwrap())).collect())
    }
    pub fn end(&self) -> Result<(), DecodeError> {
        if self.at == self.data.len() { Ok(()) } else { Err(DecodeError("trailing bytes")) }
    }
}

impl ToHost {
    pub fn encode(&self) -> Vec<u8> {
        use ToHost::*;
        let mut w;
        match self {
            Hello { version, cache_root, downloads, locale, agent_pages } => {
                w = Writer::new(1);
                w.u32(*version).str(cache_root).str(downloads).str(locale).str(agent_pages);
            }
            Open { view, profile, url, width, height, scale, fps } => {
                w = Writer::new(2);
                w.u32(*view).str(profile).str(url).u32(*width).u32(*height).f32(*scale).u32(*fps);
            }
            Close { view } => {
                w = Writer::new(3);
                w.u32(*view);
            }
            Resize { view, width, height, scale } => {
                w = Writer::new(4);
                w.u32(*view).u32(*width).u32(*height).f32(*scale);
            }
            Navigate { view, url } => {
                w = Writer::new(5);
                w.u32(*view).str(url);
            }
            Back { view } => {
                w = Writer::new(6);
                w.u32(*view);
            }
            Forward { view } => {
                w = Writer::new(7);
                w.u32(*view);
            }
            Reload { view, ignore_cache } => {
                w = Writer::new(8);
                w.u32(*view).bool(*ignore_cache);
            }
            Stop { view } => {
                w = Writer::new(9);
                w.u32(*view);
            }
            Hidden { view, hidden } => {
                w = Writer::new(10);
                w.u32(*view).bool(*hidden);
            }
            Focus { view, focused } => {
                w = Writer::new(11);
                w.u32(*view).bool(*focused);
            }
            FrameRate { view, fps } => {
                w = Writer::new(12);
                w.u32(*view).u32(*fps);
            }
            MouseMove { view, x, y, modifiers, leave } => {
                w = Writer::new(13);
                w.u32(*view).i32(*x).i32(*y).u32(*modifiers).bool(*leave);
            }
            MouseButton { view, x, y, modifiers, button, up, clicks } => {
                w = Writer::new(14);
                w.u32(*view).i32(*x).i32(*y).u32(*modifiers).u8(*button).bool(*up).u8(*clicks);
            }
            Wheel { view, x, y, modifiers, dx, dy } => {
                w = Writer::new(15);
                w.u32(*view).i32(*x).i32(*y).u32(*modifiers).i32(*dx).i32(*dy);
            }
            Key { view, kind, modifiers, windows_code, native_code, character, unmodified } => {
                w = Writer::new(16);
                w.u32(*view).u8(*kind).u32(*modifiers).i32(*windows_code).i32(*native_code).u16(*character).u16(*unmodified);
            }
            Text { view, text } => {
                w = Writer::new(17);
                w.u32(*view).str(text);
            }
            Edit { view, command } => {
                w = Writer::new(18);
                w.u32(*view).u8(*command);
            }
            FrameDone { view, serial, slot } => {
                w = Writer::new(19);
                w.u32(*view).u32(*serial).u8(*slot);
            }
            FilesChosen { request, paths } => {
                w = Writer::new(20);
                w.u32(*request).strs(paths);
            }
            DownloadAnswer { download, accept } => {
                w = Writer::new(21);
                w.u32(*download).bool(*accept);
            }
            DownloadCancel { download } => {
                w = Writer::new(22);
                w.u32(*download);
            }
            Mute { view, muted } => {
                w = Writer::new(23);
                w.u32(*view).bool(*muted);
            }
            Zoom { view, level } => {
                w = Writer::new(24);
                w.u32(*view).f64(*level);
            }
            ExitFullscreen { view } => {
                w = Writer::new(25);
                w.u32(*view);
            }
            MouseDelta { view, dx, dy, modifiers } => {
                w = Writer::new(26);
                w.u32(*view).i32(*dx).i32(*dy).u32(*modifiers);
            }
            DialogAnswer { request, ok, text } => {
                w = Writer::new(27);
                w.u32(*request).bool(*ok).str(text);
            }
            ReleasePointer { view } => {
                w = Writer::new(28);
                w.u32(*view);
            }
            Shutdown => {
                w = Writer::new(255);
            }
        }
        w.finish()
    }

    pub fn decode(data: &[u8]) -> Result<ToHost, DecodeError> {
        use ToHost::*;
        let mut r = Reader::new(data);
        let tag = r.u8()?;
        let m = match tag {
            1 => Hello { version: r.u32()?, cache_root: r.str()?, downloads: r.str()?, locale: r.str()?, agent_pages: r.str()? },
            2 => Open { view: r.u32()?, profile: r.str()?, url: r.str()?, width: r.u32()?, height: r.u32()?, scale: r.f32()?, fps: r.u32()? },
            3 => Close { view: r.u32()? },
            4 => Resize { view: r.u32()?, width: r.u32()?, height: r.u32()?, scale: r.f32()? },
            5 => Navigate { view: r.u32()?, url: r.str()? },
            6 => Back { view: r.u32()? },
            7 => Forward { view: r.u32()? },
            8 => Reload { view: r.u32()?, ignore_cache: r.bool()? },
            9 => Stop { view: r.u32()? },
            10 => Hidden { view: r.u32()?, hidden: r.bool()? },
            11 => Focus { view: r.u32()?, focused: r.bool()? },
            12 => FrameRate { view: r.u32()?, fps: r.u32()? },
            13 => MouseMove { view: r.u32()?, x: r.i32()?, y: r.i32()?, modifiers: r.u32()?, leave: r.bool()? },
            14 => MouseButton { view: r.u32()?, x: r.i32()?, y: r.i32()?, modifiers: r.u32()?, button: r.u8()?, up: r.bool()?, clicks: r.u8()? },
            15 => Wheel { view: r.u32()?, x: r.i32()?, y: r.i32()?, modifiers: r.u32()?, dx: r.i32()?, dy: r.i32()? },
            16 => Key { view: r.u32()?, kind: r.u8()?, modifiers: r.u32()?, windows_code: r.i32()?, native_code: r.i32()?, character: r.u16()?, unmodified: r.u16()? },
            17 => Text { view: r.u32()?, text: r.str()? },
            18 => Edit { view: r.u32()?, command: r.u8()? },
            19 => FrameDone { view: r.u32()?, serial: r.u32()?, slot: r.u8()? },
            20 => FilesChosen { request: r.u32()?, paths: r.strs()? },
            21 => DownloadAnswer { download: r.u32()?, accept: r.bool()? },
            22 => DownloadCancel { download: r.u32()? },
            23 => Mute { view: r.u32()?, muted: r.bool()? },
            24 => Zoom { view: r.u32()?, level: r.f64()? },
            25 => ExitFullscreen { view: r.u32()? },
            26 => MouseDelta { view: r.u32()?, dx: r.i32()?, dy: r.i32()?, modifiers: r.u32()? },
            27 => DialogAnswer { request: r.u32()?, ok: r.bool()?, text: r.str()? },
            28 => ReleasePointer { view: r.u32()? },
            255 => Shutdown,
            _ => return Err(DecodeError("unknown message")),
        };
        r.end()?;
        Ok(m)
    }
}

impl ToClient {
    pub fn encode(&self) -> Vec<u8> {
        use ToClient::*;
        let mut w;
        match self {
            Ready { version, chromium } => {
                w = Writer::new(1);
                w.u32(*version).str(chromium);
            }
            Surface { view, serial, width, height, slot_bytes } => {
                w = Writer::new(2);
                w.u32(*view).u32(*serial).u32(*width).u32(*height).u64(*slot_bytes);
            }
            Frame { view, serial, slot, width, height, rects } => {
                w = Writer::new(3);
                w.u32(*view).u32(*serial).u8(*slot).u32(*width).u32(*height).rects(rects);
            }
            Cursor { view, kind } => {
                w = Writer::new(4);
                w.u32(*view).u8(*kind);
            }
            Address { view, url } => {
                w = Writer::new(5);
                w.u32(*view).str(url);
            }
            Title { view, title } => {
                w = Writer::new(6);
                w.u32(*view).str(title);
            }
            Loading { view, loading, back, forward } => {
                w = Writer::new(7);
                w.u32(*view).bool(*loading).bool(*back).bool(*forward);
            }
            Progress { view, progress } => {
                w = Writer::new(8);
                w.u32(*view).f32(*progress);
            }
            LoadFailed { view, code, text, url } => {
                w = Writer::new(9);
                w.u32(*view).i32(*code).str(text).str(url);
            }
            Popup { view, opener, url, foreground } => {
                w = Writer::new(10);
                w.u32(*view).u32(*opener).str(url).bool(*foreground);
            }
            Closed { view } => {
                w = Writer::new(11);
                w.u32(*view);
            }
            Fullscreen { view, on } => {
                w = Writer::new(12);
                w.u32(*view).bool(*on);
            }
            AudioStart { view, rate, channels } => {
                w = Writer::new(13);
                w.u32(*view).u32(*rate).u8(*channels);
            }
            Audio { view, samples } => {
                w = Writer::new(14);
                w.u32(*view).f32s(samples);
            }
            AudioStop { view } => {
                w = Writer::new(15);
                w.u32(*view);
            }
            FileDialog { view, request, mode, title, default_path, filters } => {
                w = Writer::new(16);
                w.u32(*view).u32(*request).u8(*mode).str(title).str(default_path).strs(filters);
            }
            DownloadAsk { view, download, name, size, mime } => {
                w = Writer::new(17);
                w.u32(*view).u32(*download).str(name).i64(*size).str(mime);
            }
            DownloadState { download, received, total, done, failed, path } => {
                w = Writer::new(18);
                w.u32(*download).i64(*received).i64(*total).bool(*done).bool(*failed).str(path);
            }
            Crashed { view, reason } => {
                w = Writer::new(19);
                w.u32(*view).str(reason);
            }
            PointerLock { view, locked } => {
                w = Writer::new(20);
                w.u32(*view).bool(*locked);
            }
            Notice { view, text } => {
                w = Writer::new(21);
                w.u32(*view).str(text);
            }
            Log { text } => {
                w = Writer::new(22);
                w.str(text);
            }
            Dialog { view, request, kind, origin, message, default_text } => {
                w = Writer::new(23);
                w.u32(*view).u32(*request).u8(*kind).str(origin).str(message).str(default_text);
            }
            Clipboard { view, text } => {
                w = Writer::new(24);
                w.u32(*view).str(text);
            }
            Editing { view, on } => {
                w = Writer::new(25);
                w.u32(*view).bool(*on);
            }
        }
        w.finish()
    }

    pub fn decode(data: &[u8]) -> Result<ToClient, DecodeError> {
        use ToClient::*;
        let mut r = Reader::new(data);
        let tag = r.u8()?;
        let m = match tag {
            1 => Ready { version: r.u32()?, chromium: r.str()? },
            2 => Surface { view: r.u32()?, serial: r.u32()?, width: r.u32()?, height: r.u32()?, slot_bytes: r.u64()? },
            3 => Frame { view: r.u32()?, serial: r.u32()?, slot: r.u8()?, width: r.u32()?, height: r.u32()?, rects: r.rects()? },
            4 => Cursor { view: r.u32()?, kind: r.u8()? },
            5 => Address { view: r.u32()?, url: r.str()? },
            6 => Title { view: r.u32()?, title: r.str()? },
            7 => Loading { view: r.u32()?, loading: r.bool()?, back: r.bool()?, forward: r.bool()? },
            8 => Progress { view: r.u32()?, progress: r.f32()? },
            9 => LoadFailed { view: r.u32()?, code: r.i32()?, text: r.str()?, url: r.str()? },
            10 => Popup { view: r.u32()?, opener: r.u32()?, url: r.str()?, foreground: r.bool()? },
            11 => Closed { view: r.u32()? },
            12 => Fullscreen { view: r.u32()?, on: r.bool()? },
            13 => AudioStart { view: r.u32()?, rate: r.u32()?, channels: r.u8()? },
            14 => Audio { view: r.u32()?, samples: r.f32s()? },
            15 => AudioStop { view: r.u32()? },
            16 => FileDialog { view: r.u32()?, request: r.u32()?, mode: r.u8()?, title: r.str()?, default_path: r.str()?, filters: r.strs()? },
            17 => DownloadAsk { view: r.u32()?, download: r.u32()?, name: r.str()?, size: r.i64()?, mime: r.str()? },
            18 => DownloadState { download: r.u32()?, received: r.i64()?, total: r.i64()?, done: r.bool()?, failed: r.bool()?, path: r.str()? },
            19 => Crashed { view: r.u32()?, reason: r.str()? },
            20 => PointerLock { view: r.u32()?, locked: r.bool()? },
            21 => Notice { view: r.u32()?, text: r.str()? },
            22 => Log { text: r.str()? },
            23 => Dialog { view: r.u32()?, request: r.u32()?, kind: r.u8()?, origin: r.str()?, message: r.str()?, default_text: r.str()? },
            24 => Clipboard { view: r.u32()?, text: r.str()? },
            25 => Editing { view: r.u32()?, on: r.bool()? },
            _ => return Err(DecodeError("unknown message")),
        };
        r.end()?;
        Ok(m)
    }
}

/// Copies the rectangle `r` of a `width`-pixel-wide BGRA picture `src` into the RGBA picture
/// `dst` of the same size, swapping red and blue (CEF paints BGRA; Godot's images are RGBA).
pub fn copy_rect_bgra_to_rgba(src: &[u8], dst: &mut [u8], width: usize, r: Rect) {
    let stride = width * 4;
    for row in r.y as usize..(r.y + r.h) as usize {
        let start = row * stride + r.x as usize * 4;
        let end = start + r.w as usize * 4;
        let s = &src[start..end];
        let d = &mut dst[start..end];
        for (dp, sp) in d.chunks_exact_mut(4).zip(s.chunks_exact(4)) {
            dp[0] = sp[2];
            dp[1] = sp[1];
            dp[2] = sp[0];
            dp[3] = sp[3];
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn host_round_trip(m: ToHost) {
        let bytes = m.encode();
        assert_eq!(ToHost::decode(&bytes), Ok(m.clone()), "{m:?}");
        // Every shorter prefix is refused, never misread.
        for n in 0..bytes.len() {
            assert!(ToHost::decode(&bytes[..n]).is_err(), "prefix {n} of {m:?}");
        }
    }

    fn client_round_trip(m: ToClient) {
        let bytes = m.encode();
        assert_eq!(ToClient::decode(&bytes), Ok(m.clone()), "{m:?}");
        for n in 0..bytes.len() {
            assert!(ToClient::decode(&bytes[..n]).is_err(), "prefix {n} of {m:?}");
        }
    }

    #[test]
    fn every_message_to_the_host_round_trips() {
        use ToHost::*;
        for m in [
            Hello { version: VERSION, cache_root: "/h/.agent-agora/browser".into(), downloads: "/h/Downloads".into(), locale: "en-US".into(), agent_pages: "http://127.0.0.1:8765/screen/".into() },
            Open { view: 1, profile: "owner".into(), url: "https://example.com/é".into(), width: 1920, height: 1080, scale: 1.0, fps: 60 },
            Close { view: 7 },
            Resize { view: 1, width: 1280, height: 720, scale: 1.5 },
            Navigate { view: 1, url: "https://www.youtube.com".into() },
            Back { view: 1 },
            Forward { view: 1 },
            Reload { view: 1, ignore_cache: true },
            Stop { view: 1 },
            Hidden { view: 1, hidden: true },
            Focus { view: 1, focused: false },
            FrameRate { view: 1, fps: 30 },
            MouseMove { view: 1, x: -3, y: 400, modifiers: flags::SHIFT, leave: false },
            MouseButton { view: 1, x: 10, y: 20, modifiers: 0, button: button::RIGHT, up: true, clicks: 2 },
            Wheel { view: 1, x: 10, y: 20, modifiers: 0, dx: 0, dy: -120 },
            Key { view: 1, kind: key_kind::CHAR, modifiers: 0, windows_code: 0x41, native_code: 38, character: 'a' as u16, unmodified: 'a' as u16 },
            Text { view: 1, text: "日本語".into() },
            Edit { view: 1, command: edit::PASTE },
            FrameDone { view: 1, serial: 2, slot: 1 },
            FilesChosen { request: 3, paths: vec!["/a b/c.png".into(), "/d".into()] },
            FilesChosen { request: 4, paths: vec![] },
            DownloadAnswer { download: 2, accept: true },
            DownloadCancel { download: 2 },
            Mute { view: 1, muted: true },
            Zoom { view: 1, level: -0.5 },
            ExitFullscreen { view: 1 },
            MouseDelta { view: 1, dx: -12, dy: 7, modifiers: flags::LEFT_MOUSE },
            DialogAnswer { request: 3, ok: true, text: "yes".into() },
            ReleasePointer { view: 1 },
            Shutdown,
        ] {
            host_round_trip(m);
        }
    }

    #[test]
    fn every_message_to_the_game_round_trips() {
        use ToClient::*;
        for m in [
            Ready { version: VERSION, chromium: "154.0.8037.98".into() },
            Surface { view: 1, serial: 2, width: 1920, height: 1080, slot_bytes: 1920 * 1080 * 4 },
            Frame { view: 1, serial: 2, slot: 0, width: 1920, height: 1080, rects: vec![Rect::new(0, 0, 10, 10), Rect::new(5, 6, 7, 8)] },
            Cursor { view: 1, kind: cursor::HAND },
            Address { view: 1, url: "https://x.y/".into() },
            Title { view: 1, title: "A title".into() },
            Loading { view: 1, loading: true, back: false, forward: true },
            Progress { view: 1, progress: 0.5 },
            LoadFailed { view: 1, code: -105, text: "ERR_NAME_NOT_RESOLVED".into(), url: "https://nope.invalid".into() },
            Popup { view: HOST_VIEW_BASE + 1, opener: 1, url: "https://accounts.example".into(), foreground: true },
            Closed { view: 1 },
            Fullscreen { view: 1, on: true },
            AudioStart { view: 1, rate: 48000, channels: 2 },
            Audio { view: 1, samples: vec![0.0, 0.5, -0.5, 1.0] },
            AudioStop { view: 1 },
            FileDialog { view: 1, request: 9, mode: file_mode::OPEN_MULTIPLE, title: "".into(), default_path: "".into(), filters: vec!["image/*".into(), ".txt".into()] },
            DownloadAsk { view: 1, download: 5, name: "file.zip".into(), size: -1, mime: "application/zip".into() },
            DownloadState { download: 5, received: 10, total: 100, done: false, failed: false, path: "/h/Downloads/file.zip".into() },
            Crashed { view: 1, reason: "killed".into() },
            PointerLock { view: 1, locked: true },
            Notice { view: 1, text: "Download saved".into() },
            Log { text: "hello".into() },
            Dialog { view: 1, request: 3, kind: 2, origin: "https://a.b".into(), message: "Name?".into(), default_text: "x".into() },
            Clipboard { view: 1, text: "copied ✓".into() },
            Editing { view: 1, on: true },
            Editing { view: HOST_VIEW_BASE + 2, on: false },
        ] {
            client_round_trip(m);
        }
    }

    #[test]
    fn garbage_is_refused() {
        assert!(ToHost::decode(&[]).is_err());
        assert!(ToHost::decode(&[200]).is_err());
        assert!(ToClient::decode(&[0]).is_err());
        // Trailing bytes.
        let mut bytes = ToHost::Stop { view: 1 }.encode();
        bytes.push(0);
        assert!(ToHost::decode(&bytes).is_err());
        // A length far past the message.
        let mut w = Writer::new(5);
        w.u32(1).u32(u32::MAX);
        assert!(ToHost::decode(&w.finish()).is_err());
        // Not-a-number coordinates never reach CEF.
        let mut w = Writer::new(4);
        w.u32(1).u32(10).u32(10).f32(f32::NAN);
        assert!(ToHost::decode(&w.finish()).is_err());
        // A bool that is neither.
        let mut w = Writer::new(10);
        w.u32(1).u8(2);
        assert!(ToHost::decode(&w.finish()).is_err());
    }

    #[test]
    fn rects_clamp_and_join() {
        assert_eq!(Rect::new(-5, -5, 20, 20).clamp(10, 10), Rect::new(0, 0, 10, 10));
        assert!(Rect::new(20, 0, 5, 5).clamp(10, 10).is_empty());
        assert_eq!(Rect::new(0, 0, 2, 2).union(Rect::new(5, 5, 1, 1)), Rect::new(0, 0, 6, 6));
        assert_eq!(Rect::default().union(Rect::new(1, 1, 1, 1)), Rect::new(1, 1, 1, 1));
    }

    #[test]
    fn bgra_rect_copies_swap_red_and_blue_inside_the_rect_only() {
        let width = 4;
        let src: Vec<u8> = (0..4 * 3).flat_map(|i| [1u8, 2, 3, i as u8]).collect();
        let mut dst = vec![0u8; src.len()];
        copy_rect_bgra_to_rgba(&src, &mut dst, width, Rect::new(1, 1, 2, 1));
        for (i, px) in dst.chunks_exact(4).enumerate() {
            let (x, y) = (i % width, i / width);
            if y == 1 && (1..3).contains(&x) {
                assert_eq!(px, &[3, 2, 1, i as u8]);
            } else {
                assert_eq!(px, &[0, 0, 0, 0]);
            }
        }
    }
}
