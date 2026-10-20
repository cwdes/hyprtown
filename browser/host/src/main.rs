//! `agora-browser-host`: the game's browser, a CEF (Chromium) browser process of its own.
//!
//! The game starts this program with one end of a `SOCK_SEQPACKET` socket pair as descriptor 3
//! and nothing else to connect to: no port, no socket file. Everything it does is asked for over
//! that socket (`agora_browser_protocol`), and everything it shows goes back over it, the pixels
//! through shared memory. When the game goes away the socket closes, and this process closes
//! its pages and exits; CEF's own processes (renderers, the GPU process, the zygote) exit with it.
//!
//! The same executable is CEF's subprocess: CEF starts it again with `--type=renderer` and the
//! like, and `execute_process` runs that role and returns.

mod handlers;
mod outbox;
mod renderer;
mod views;

use agora_browser_protocol::{self as proto, ToClient, ToHost, transport};
use cef::{args::Args, *};
use std::os::fd::{FromRawFd, OwnedFd, RawFd};
use std::sync::atomic::{AtomicBool, AtomicI64, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};

/// The descriptor the game hands over.
const SOCKET_FD: RawFd = 3;

/// When CEF next asked to have its work done, in milliseconds since `EPOCH` (i64::MAX: not
/// asked), and the eventfd that wakes the loop when it asks from another thread.
static PUMP_AT: AtomicI64 = AtomicI64::new(i64::MAX);
static WAKE_FD: AtomicI64 = AtomicI64::new(-1);
static QUIT: AtomicBool = AtomicBool::new(false);
/// CEF's context is up: browsers may be created (before that, what the game asks waits).
static CONTEXT_READY: AtomicBool = AtomicBool::new(false);
static EPOCH: std::sync::OnceLock<Instant> = std::sync::OnceLock::new();

fn now_ms() -> i64 {
    EPOCH.get_or_init(Instant::now).elapsed().as_millis() as i64
}

/// CEF wants `do_message_loop_work()` after `delay_ms` (from any thread).
pub fn schedule_pump(delay_ms: i64) {
    let at = now_ms() + delay_ms.clamp(0, 1000);
    PUMP_AT.fetch_min(at, Ordering::AcqRel);
    let fd = WAKE_FD.load(Ordering::Acquire);
    if fd >= 0 {
        let one: u64 = 1;
        unsafe {
            libc::write(fd as i32, (&one as *const u64).cast(), 8);
        }
    }
}

wrap_app! {
    pub struct HostApp {}
    impl App {
        fn on_before_command_line_processing(&self, process_type: Option<&CefString>, command_line: Option<&mut CommandLine>) {
            let Some(cl) = command_line else { return };
            // Only the browser process (no --type) takes these; CEF passes what subprocesses need.
            if process_type.map(|t| !t.to_string().is_empty()).unwrap_or(false) {
                return;
            }
            // Cookies and saved logins are kept with a fixed key (Chromium's "basic" store) rather
            // than in the desktop keyring, which would otherwise ask for a password: the profile is
            // protected by its folder's permissions (0700), as the Agora server's Chrome is (DECISIONS 55).
            cl.append_switch_with_value(Some(&"password-store".into()), Some(&"basic".into()));
            // Pages are drawn off screen into the game's textures, so the browser needs no
            // display connection of its own: Ozone's headless platform keeps it off the
            // compositor (and is the one where the device scale factor CEF is given applies:
            // under Wayland the output's own scale wins). The GPU is still used (ANGLE on the
            // render node: WebGL 2 and video decode are hardware accelerated). The cost: the
            // page's clipboard is its own, bridged by the game (Ctrl+C/X/V).
            cl.append_switch_with_value(Some(&"ozone-platform".into()), Some(&"headless".into()));
            // Off screen, Chromium's hardware video decoder (VA-API) fails on its first frame ("video decode
            // error"): a plain <video> stops dead, YouTube only recovers after retrying. Software decoding plays
            // 1080p60 VP9 at full rate for about 0.4 of a core (measured, docs/DECISIONS.md 100).
            cl.append_switch(Some(&"disable-accelerated-video-decode".into()));
            // Media keys and the system's "now playing" belong to the game, not to this page.
            cl.append_switch_with_value(Some(&"disable-features".into()), Some(&"HardwareMediaKeyHandling,MediaSessionService".into()));
            if let Ok(extra) = std::env::var("AGORA_BROWSER_FLAGS") {
                // Development only (e.g. "--enable-logging=stderr"): never a debugging port.
                for flag in extra.split_whitespace() {
                    let flag = flag.trim_start_matches("--");
                    if flag.starts_with("remote-debugging") {
                        continue;
                    }
                    match flag.split_once('=') {
                        Some((k, v)) => cl.append_switch_with_value(Some(&k.into()), Some(&v.into())),
                        None => cl.append_switch(Some(&flag.into())),
                    }
                }
            }
        }

        fn browser_process_handler(&self) -> Option<BrowserProcessHandler> {
            Some(HostProcessHandler::new())
        }

        fn render_process_handler(&self) -> Option<RenderProcessHandler> {
            Some(renderer::AgoraRenderProcess::new())
        }
    }
}

wrap_browser_process_handler! {
    pub struct HostProcessHandler {}
    impl BrowserProcessHandler {
        fn on_schedule_message_pump_work(&self, delay_ms: i64) {
            schedule_pump(delay_ms);
        }
        fn on_context_initialized(&self) {
            CONTEXT_READY.store(true, Ordering::Release);
            schedule_pump(0);
        }
    }
}

fn main() {
    let _ = api_hash(sys::CEF_API_VERSION_LAST, 0);
    let args = Args::new();
    let mut app = HostApp::new();
    let code = execute_process(Some(args.as_main_args()), Some(&mut app), std::ptr::null_mut());
    if code >= 0 {
        std::process::exit(code);
    }
    std::process::exit(run_browser(&args, &mut app));
}

fn fail(text: &str) -> i32 {
    eprintln!("agora-browser-host: {text}");
    1
}

fn run_browser(args: &Args, app: &mut App) -> i32 {
    // The socket from the game, and nothing else.
    let mut st: libc::stat = unsafe { std::mem::zeroed() };
    if unsafe { libc::fstat(SOCKET_FD, &mut st) } != 0 || (st.st_mode & libc::S_IFMT) != libc::S_IFSOCK {
        return fail("started without the game's socket (descriptor 3); this program is started by the game");
    }
    let sock = unsafe { OwnedFd::from_raw_fd(SOCKET_FD) };
    unsafe {
        libc::fcntl(SOCKET_FD, libc::F_SETFD, libc::FD_CLOEXEC);
    }
    let sock_fd = SOCKET_FD;
    let out = Arc::new(outbox::Outbox::new(sock_fd));

    // The first message says where profiles and downloads live.
    let mut buf = vec![0u8; transport::MAX_MESSAGE];
    let hello = match wait_readable(sock_fd, 10_000).and_then(|_| transport::recv(sock_fd, &mut buf, true)) {
        Ok(Some((n, _))) => ToHost::decode(&buf[..n]),
        _ => return fail("no hello from the game"),
    };
    let (cache_root, downloads, locale, agent_pages) = match hello {
        Ok(ToHost::Hello { version, cache_root, downloads, locale, agent_pages }) if version == proto::VERSION => (cache_root, downloads, locale, agent_pages),
        Ok(ToHost::Hello { version, .. }) => {
            return fail(&format!("the game speaks protocol {version}, this host {}; rebuild with tools/build_browser.sh", proto::VERSION));
        }
        _ => return fail("the game's first message was not a hello"),
    };
    if let Err(e) = private_dir(&cache_root) {
        return fail(&format!("cannot make the profile folder {cache_root}: {e}"));
    }

    let wake = unsafe { libc::eventfd(0, libc::EFD_CLOEXEC | libc::EFD_NONBLOCK) };
    WAKE_FD.store(wake as i64, Ordering::Release);

    let exe = std::env::current_exe().unwrap_or_default();
    let settings = Settings {
        no_sandbox: 0,
        browser_subprocess_path: exe.to_string_lossy().as_ref().into(),
        multi_threaded_message_loop: 0,
        external_message_pump: 1,
        windowless_rendering_enabled: 1,
        // No Chromium switch reaches this browser from outside: only the ones set in
        // on_before_command_line_processing (never a debugging port).
        command_line_args_disabled: 1,
        root_cache_path: cache_root.as_str().into(),
        persist_session_cookies: 1,
        locale: locale.as_str().into(),
        log_severity: if std::env::var("AGORA_BROWSER_FLAGS").is_ok() { LogSeverity::INFO } else { LogSeverity::ERROR },
        remote_debugging_port: 0,
        background_color: 0xFF000000,
        ..Default::default()
    };
    if initialize(Some(args.as_main_args()), Some(&settings), Some(app), std::ptr::null_mut()) != 1 {
        let _ = out.send(&ToClient::Log { text: "CEF failed to start".into() }, None);
        return fail("CEF failed to initialize");
    }
    let chromium = format!("{}.{}.{}.{}", sys::CHROME_VERSION_MAJOR, sys::CHROME_VERSION_MINOR, sys::CHROME_VERSION_BUILD, sys::CHROME_VERSION_PATCH);
    let mut waiting: Vec<ToHost> = Vec::new();
    let mut announced = false;

    let shared = handlers::Shared::new(out.clone(), cache_root, downloads, agent_pages);
    views::install(shared);
    schedule_pump(0);

    // If the game dies without closing the socket cleanly (it always closes: the kernel does),
    // or this loop wedges, a watchdog ends the process.
    let parent = unsafe { libc::getppid() };
    std::thread::spawn(move || {
        loop {
            std::thread::sleep(Duration::from_secs(2));
            if unsafe { libc::getppid() } != parent {
                std::thread::sleep(Duration::from_secs(8));
                unsafe { libc::_exit(0) };
            }
        }
    });

    let mut closing_since: Option<Instant> = None;
    loop {
        let wait = {
            let at = PUMP_AT.load(Ordering::Acquire);
            if at == i64::MAX { 33 } else { (at - now_ms()).clamp(0, 33) }
        };
        let mut fds = [
            libc::pollfd { fd: sock_fd, events: libc::POLLIN | if out.pending() { libc::POLLOUT } else { 0 }, revents: 0 },
            libc::pollfd { fd: wake, events: libc::POLLIN, revents: 0 },
        ];
        unsafe {
            libc::poll(fds.as_mut_ptr(), 2, wait as i32);
        }
        if fds[1].revents & libc::POLLIN != 0 {
            let mut v: u64 = 0;
            unsafe {
                libc::read(wake, (&mut v as *mut u64).cast(), 8);
            }
        }
        if fds[0].revents & (libc::POLLIN | libc::POLLHUP | libc::POLLERR) != 0 && !QUIT.load(Ordering::Acquire) {
            loop {
                match transport::recv(sock_fd, &mut buf, false) {
                    Ok(Some((n, _fd))) => match ToHost::decode(&buf[..n]) {
                        Ok(ToHost::Shutdown) => QUIT.store(true, Ordering::Release),
                        Ok(message) if !announced => waiting.push(message),
                        Ok(message) => views::handle(message),
                        Err(e) => eprintln!("agora-browser-host: dropped a message ({})", e.0),
                    },
                    Ok(None) => {
                        QUIT.store(true, Ordering::Release);
                        break;
                    }
                    Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => break,
                    Err(_) => {
                        QUIT.store(true, Ordering::Release);
                        break;
                    }
                }
            }
        }
        if fds[0].revents & libc::POLLOUT != 0 {
            out.flush();
        }
        let at = PUMP_AT.load(Ordering::Acquire);
        if at == i64::MAX || at <= now_ms() || wait == 33 {
            PUMP_AT.store(i64::MAX, Ordering::Release);
            do_message_loop_work();
        }
        if !announced && CONTEXT_READY.load(Ordering::Acquire) {
            announced = true;
            let _ = out.send(&ToClient::Ready { version: proto::VERSION, chromium: chromium.clone() }, None);
            for message in waiting.drain(..) {
                views::handle(message);
            }
        }
        if QUIT.load(Ordering::Acquire) {
            let since = *closing_since.get_or_insert_with(|| {
                views::close_all();
                Instant::now()
            });
            if views::count() == 0 || since.elapsed() > Duration::from_secs(4) {
                break;
            }
        }
    }
    // Let CEF finish closing (it flushes cookies and the profile on the way out).
    for _ in 0..20 {
        do_message_loop_work();
        std::thread::sleep(Duration::from_millis(5));
    }
    views::uninstall();
    shutdown();
    drop(sock);
    0
}

fn wait_readable(fd: RawFd, ms: i32) -> std::io::Result<()> {
    let mut p = libc::pollfd { fd, events: libc::POLLIN, revents: 0 };
    let n = unsafe { libc::poll(&mut p, 1, ms) };
    if n == 1 { Ok(()) } else { Err(std::io::Error::new(std::io::ErrorKind::TimedOut, "timed out")) }
}

/// Makes `path` (and its parents) if missing, and keeps it to its owner: 0700.
pub fn private_dir(path: &str) -> std::io::Result<()> {
    use std::os::unix::fs::{DirBuilderExt, PermissionsExt};
    std::fs::DirBuilder::new().recursive(true).mode(0o700).create(path)?;
    std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o700))
}
