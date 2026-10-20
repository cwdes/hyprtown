//! Messages to the game. The socket is never allowed to stall CEF: a send that would block is
//! queued (in order) and flushed when the loop sees the socket writable again, and the kinds of
//! message that are only worth having fresh (audio) are dropped rather than queued.

use agora_browser_protocol::{ToClient, transport};
use std::collections::VecDeque;
use std::os::fd::{AsRawFd, OwnedFd, RawFd};
use std::sync::Mutex;

pub struct Outbox {
    sock: RawFd,
    queue: Mutex<VecDeque<(Vec<u8>, Option<OwnedFd>)>>,
}

impl Outbox {
    pub fn new(sock: RawFd) -> Self {
        Outbox { sock, queue: Mutex::new(VecDeque::new()) }
    }

    /// Sends (or queues) a message; `fd` rides along and is closed here once sent.
    pub fn send(&self, message: &ToClient, fd: Option<OwnedFd>) -> bool {
        let bytes = message.encode();
        let mut queue = self.queue.lock().unwrap();
        if queue.is_empty() {
            match transport::send(self.sock, &bytes, fd.as_ref().map(|f| f.as_raw_fd()), false) {
                Ok(()) => return true,
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {}
                Err(_) => return false,
            }
        }
        if queue.len() > 4096 {
            // The game has stopped reading for a long while; it will be told everything afresh.
            return false;
        }
        queue.push_back((bytes, fd));
        true
    }

    /// Sends only if it can go at once (audio: late is useless).
    pub fn send_now(&self, message: &ToClient) -> bool {
        let queue = self.queue.lock().unwrap();
        if !queue.is_empty() {
            return false;
        }
        transport::send(self.sock, &message.encode(), None, false).is_ok()
    }

    pub fn pending(&self) -> bool {
        !self.queue.lock().unwrap().is_empty()
    }

    pub fn flush(&self) {
        let mut queue = self.queue.lock().unwrap();
        while let Some((bytes, fd)) = queue.front() {
            match transport::send(self.sock, bytes, fd.as_ref().map(|f| f.as_raw_fd()), false) {
                Ok(()) => {
                    queue.pop_front();
                }
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => return,
                Err(_) => {
                    queue.clear();
                    return;
                }
            }
        }
    }
}
