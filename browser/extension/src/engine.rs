//! The game's side of the socket, with no Godot in it (so the probe and the tests use it too):
//! starts `agora-browser-host` with one end of a socket pair as its descriptor 3, reads what it
//! says on a thread of its own, and hands those messages over through a channel.

use agora_browser_protocol::{self as proto, ToClient, ToHost, transport};
use std::io;
use std::os::fd::{AsRawFd, OwnedFd, RawFd};
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::mpsc::{Receiver, TryRecvError, channel};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

pub enum Incoming {
    Message(ToClient, Option<OwnedFd>),
    /// The host went away (it exited, crashed, or was never right).
    Gone,
}

pub struct Engine {
    child: Child,
    sock: OwnedFd,
    rx: Receiver<Incoming>,
    reader: Option<JoinHandle<()>>,
}

/// What the host's environment keeps of the game's: enough to find the display, the GPU, fonts
/// and the locale; nothing else (no keys or tokens the game's environment might hold).
const ENVIRONMENT: &[&str] = &[
    "HOME", "USER", "LOGNAME", "PATH", "LANG", "LANGUAGE", "LC_ALL", "LC_CTYPE", "LC_MESSAGES", "TZ",
    "XDG_RUNTIME_DIR", "XDG_SESSION_TYPE", "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "XDG_DATA_HOME", "XDG_DATA_DIRS",
    "WAYLAND_DISPLAY", "DISPLAY", "XAUTHORITY", "FONTCONFIG_FILE", "FONTCONFIG_PATH",
];

impl Engine {
    /// Starts the host at `host` and greets it. Profiles live under `cache_root`; the agent
    /// screens' pages are at `agent_pages` (policy.rs: an agent profile loads only those, and the
    /// owner's never does).
    pub fn start(host: &Path, cache_root: &str, downloads: &str, locale: &str, agent_pages: &str) -> io::Result<Engine> {
        let (ours, theirs) = transport::socket_pair()?;
        let theirs_fd = theirs.as_raw_fd();
        let mut command = Command::new(host);
        command.env_clear();
        for key in ENVIRONMENT {
            if let Ok(value) = std::env::var(key) {
                command.env(key, value);
            }
        }
        let debug = std::env::var("AGORA_BROWSER_FLAGS").ok();
        if let Some(flags) = &debug {
            command.env("AGORA_BROWSER_FLAGS", flags);
        }
        command.stdin(Stdio::null()).stdout(Stdio::null());
        // CEF's own log can name pages; it is kept only when debugging.
        command.stderr(if debug.is_some() { Stdio::inherit() } else { Stdio::null() });
        unsafe {
            command.pre_exec(move || {
                // Our end of the pair becomes descriptor 3, inherited; every other one we hold is close-on-exec.
                if theirs_fd == 3 {
                    if libc::fcntl(3, libc::F_SETFD, 0) != 0 {
                        return Err(io::Error::last_os_error());
                    }
                } else if libc::dup2(theirs_fd, 3) < 0 {
                    return Err(io::Error::last_os_error());
                }
                // Its own process group: a Ctrl+C in the game's terminal reaches the game, which
                // then closes the browser properly.
                libc::setpgid(0, 0);
                Ok(())
            });
        }
        let child = command.spawn()?;
        drop(theirs);
        let (tx, rx) = channel();
        let read_fd = ours.as_raw_fd();
        let reader = std::thread::Builder::new().name("agora-browser-reader".into()).spawn(move || {
            let mut buf = vec![0u8; transport::MAX_MESSAGE];
            loop {
                match transport::recv(read_fd, &mut buf, true) {
                    Ok(Some((n, fd))) => match ToClient::decode(&buf[..n]) {
                        Ok(m) => {
                            if tx.send(Incoming::Message(m, fd)).is_err() {
                                return;
                            }
                        }
                        Err(_) => continue,
                    },
                    Ok(None) | Err(_) => {
                        let _ = tx.send(Incoming::Gone);
                        return;
                    }
                }
            }
        })?;
        let engine = Engine { child, sock: ours, rx, reader: Some(reader) };
        engine.send(&ToHost::Hello {
            version: proto::VERSION,
            cache_root: cache_root.to_string(),
            downloads: downloads.to_string(),
            locale: locale.to_string(),
            agent_pages: agent_pages.to_string(),
        })?;
        Ok(engine)
    }

    pub fn send(&self, message: &ToHost) -> io::Result<()> {
        transport::send(self.sock.as_raw_fd(), &message.encode(), None, true)
    }

    pub fn try_recv(&self) -> Option<Incoming> {
        match self.rx.try_recv() {
            Ok(m) => Some(m),
            Err(TryRecvError::Empty) => None,
            Err(TryRecvError::Disconnected) => Some(Incoming::Gone),
        }
    }

    pub fn recv_timeout(&self, timeout: Duration) -> Option<Incoming> {
        self.rx.recv_timeout(timeout).ok()
    }

    pub fn raw_socket(&self) -> RawFd {
        self.sock.as_raw_fd()
    }

    /// The host's process id.
    pub fn pid(&self) -> u32 {
        self.child.id()
    }

    /// Whether the host process is still running.
    pub fn alive(&mut self) -> bool {
        matches!(self.child.try_wait(), Ok(None))
    }

    /// Asks the host to close its pages and exit, waiting up to `grace` before killing it.
    pub fn shutdown(mut self, grace: Duration) {
        let _ = self.send(&ToHost::Shutdown);
        let start = Instant::now();
        while start.elapsed() < grace {
            if let Ok(Some(_)) = self.child.try_wait() {
                break;
            }
            std::thread::sleep(Duration::from_millis(20));
        }
        if let Ok(None) = self.child.try_wait() {
            let _ = self.child.kill();
            let _ = self.child.wait();
        }
        // Closing our end ends the reader.
        unsafe {
            libc::shutdown(self.sock.as_raw_fd(), libc::SHUT_RDWR);
        }
        if let Some(r) = self.reader.take() {
            let _ = r.join();
        }
    }
}

/// The host executable beside a library at `library`.
pub fn host_beside(library: &Path) -> PathBuf {
    library.parent().map(|d| d.join("agora-browser-host")).unwrap_or_else(|| PathBuf::from("agora-browser-host"))
}
