//! The socket and shared memory both sides use: a `SOCK_SEQPACKET` pair (each send is one
//! message, kept whole, in order, and may carry descriptors), and memfd-backed frames.

use std::io;
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd, RawFd};

/// Largest message either side accepts (an audio packet or a file list is far smaller).
pub const MAX_MESSAGE: usize = 1 << 20;

/// A connected pair, close-on-exec on both ends (the end handed to the host is made inheritable
/// only in the child, as descriptor 3).
pub fn socket_pair() -> io::Result<(OwnedFd, OwnedFd)> {
    let mut fds = [0 as libc::c_int; 2];
    let r = unsafe { libc::socketpair(libc::AF_UNIX, libc::SOCK_SEQPACKET | libc::SOCK_CLOEXEC, 0, fds.as_mut_ptr()) };
    if r != 0 {
        return Err(io::Error::last_os_error());
    }
    let (a, b) = unsafe { (OwnedFd::from_raw_fd(fds[0]), OwnedFd::from_raw_fd(fds[1])) };
    for fd in [&a, &b] {
        let size: libc::c_int = 4 << 20;
        unsafe {
            libc::setsockopt(fd.as_raw_fd(), libc::SOL_SOCKET, libc::SO_SNDBUF, (&size as *const libc::c_int).cast(), 4);
            libc::setsockopt(fd.as_raw_fd(), libc::SOL_SOCKET, libc::SO_RCVBUF, (&size as *const libc::c_int).cast(), 4);
        }
    }
    Ok((a, b))
}

/// Sends one message, with `fd` attached if given. With `wait` false it never blocks: a full
/// socket is `WouldBlock`.
pub fn send(sock: RawFd, data: &[u8], fd: Option<RawFd>, wait: bool) -> io::Result<()> {
    let mut iov = libc::iovec { iov_base: data.as_ptr() as *mut _, iov_len: data.len() };
    let mut msg: libc::msghdr = unsafe { std::mem::zeroed() };
    msg.msg_iov = &mut iov;
    msg.msg_iovlen = 1;
    let space = unsafe { libc::CMSG_SPACE(std::mem::size_of::<RawFd>() as u32) } as usize;
    let mut control = vec![0u8; space];
    if let Some(fd) = fd {
        msg.msg_control = control.as_mut_ptr().cast();
        msg.msg_controllen = space as _;
        unsafe {
            let cmsg = libc::CMSG_FIRSTHDR(&msg);
            (*cmsg).cmsg_level = libc::SOL_SOCKET;
            (*cmsg).cmsg_type = libc::SCM_RIGHTS;
            (*cmsg).cmsg_len = libc::CMSG_LEN(std::mem::size_of::<RawFd>() as u32) as _;
            std::ptr::write_unaligned(libc::CMSG_DATA(cmsg).cast::<RawFd>(), fd);
        }
    }
    let flags = libc::MSG_NOSIGNAL | if wait { 0 } else { libc::MSG_DONTWAIT };
    loop {
        let n = unsafe { libc::sendmsg(sock, &msg, flags) };
        if n >= 0 {
            return Ok(());
        }
        let err = io::Error::last_os_error();
        if err.kind() != io::ErrorKind::Interrupted {
            return Err(err);
        }
    }
}

/// Receives one message into `buf`, and the descriptor it carried if any. `Ok(None)` is the
/// other end closed. With `wait` false an empty socket is `WouldBlock`.
pub fn recv(sock: RawFd, buf: &mut [u8], wait: bool) -> io::Result<Option<(usize, Option<OwnedFd>)>> {
    let mut iov = libc::iovec { iov_base: buf.as_mut_ptr().cast(), iov_len: buf.len() };
    let mut msg: libc::msghdr = unsafe { std::mem::zeroed() };
    msg.msg_iov = &mut iov;
    msg.msg_iovlen = 1;
    let space = unsafe { libc::CMSG_SPACE((4 * std::mem::size_of::<RawFd>()) as u32) } as usize;
    let mut control = vec![0u8; space];
    msg.msg_control = control.as_mut_ptr().cast();
    msg.msg_controllen = space as _;
    let flags = libc::MSG_CMSG_CLOEXEC | if wait { 0 } else { libc::MSG_DONTWAIT };
    let n = loop {
        let n = unsafe { libc::recvmsg(sock, &mut msg, flags) };
        if n >= 0 {
            break n as usize;
        }
        let err = io::Error::last_os_error();
        if err.kind() != io::ErrorKind::Interrupted {
            return Err(err);
        }
    };
    let mut received: Vec<OwnedFd> = Vec::new();
    unsafe {
        let mut cmsg = libc::CMSG_FIRSTHDR(&msg);
        while !cmsg.is_null() {
            if (*cmsg).cmsg_level == libc::SOL_SOCKET && (*cmsg).cmsg_type == libc::SCM_RIGHTS {
                let data = libc::CMSG_DATA(cmsg).cast::<RawFd>();
                let count = ((*cmsg).cmsg_len as usize - libc::CMSG_LEN(0) as usize) / std::mem::size_of::<RawFd>();
                for i in 0..count {
                    received.push(OwnedFd::from_raw_fd(std::ptr::read_unaligned(data.add(i))));
                }
            }
            cmsg = libc::CMSG_NXTHDR(&msg, cmsg);
        }
    }
    if n == 0 && received.is_empty() {
        return Ok(None);
    }
    if msg.msg_flags & libc::MSG_TRUNC != 0 {
        return Err(io::Error::new(io::ErrorKind::InvalidData, "message too long"));
    }
    // A message carries at most one descriptor; any others are closed here.
    let fd = received.into_iter().next();
    Ok(Some((n, fd)))
}

/// A shared, memfd-backed mapping.
pub struct SharedMemory {
    ptr: *mut u8,
    len: usize,
    fd: OwnedFd,
}

// The mapping is plain bytes; who writes when is the protocol's business (slots and acks).
unsafe impl Send for SharedMemory {}

impl SharedMemory {
    /// New zeroed memory of `len` bytes, mapped read-write.
    pub fn create(name: &str, len: usize) -> io::Result<SharedMemory> {
        let cname = std::ffi::CString::new(name).unwrap();
        let fd = unsafe { libc::memfd_create(cname.as_ptr(), libc::MFD_CLOEXEC) };
        if fd < 0 {
            return Err(io::Error::last_os_error());
        }
        let fd = unsafe { OwnedFd::from_raw_fd(fd) };
        if unsafe { libc::ftruncate(fd.as_raw_fd(), len as libc::off_t) } != 0 {
            return Err(io::Error::last_os_error());
        }
        Self::map(fd, len, true)
    }

    /// Maps memory received from the other side; `writable` false maps it read-only.
    pub fn map(fd: OwnedFd, len: usize, writable: bool) -> io::Result<SharedMemory> {
        if len == 0 {
            return Err(io::Error::new(io::ErrorKind::InvalidInput, "empty mapping"));
        }
        let mut st: libc::stat = unsafe { std::mem::zeroed() };
        if unsafe { libc::fstat(fd.as_raw_fd(), &mut st) } != 0 {
            return Err(io::Error::last_os_error());
        }
        if (st.st_size as u64) < len as u64 {
            return Err(io::Error::new(io::ErrorKind::InvalidData, "shared memory smaller than announced"));
        }
        let prot = if writable { libc::PROT_READ | libc::PROT_WRITE } else { libc::PROT_READ };
        let ptr = unsafe { libc::mmap(std::ptr::null_mut(), len, prot, libc::MAP_SHARED, fd.as_raw_fd(), 0) };
        if ptr == libc::MAP_FAILED {
            return Err(io::Error::last_os_error());
        }
        Ok(SharedMemory { ptr: ptr.cast(), len, fd })
    }

    pub fn fd(&self) -> RawFd {
        self.fd.as_raw_fd()
    }
    pub fn len(&self) -> usize {
        self.len
    }
    pub fn is_empty(&self) -> bool {
        self.len == 0
    }
    pub fn bytes(&self) -> &[u8] {
        unsafe { std::slice::from_raw_parts(self.ptr, self.len) }
    }
    /// Only for memory mapped writable.
    #[allow(clippy::mut_from_ref)]
    pub fn bytes_mut(&mut self) -> &mut [u8] {
        unsafe { std::slice::from_raw_parts_mut(self.ptr, self.len) }
    }
}

impl Drop for SharedMemory {
    fn drop(&mut self) {
        unsafe {
            libc::munmap(self.ptr.cast(), self.len);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn messages_and_memory_cross_the_pair() {
        let (a, b) = socket_pair().unwrap();
        let mut mem = SharedMemory::create("agora-test", 4096).unwrap();
        mem.bytes_mut()[100] = 42;
        send(a.as_raw_fd(), b"hello", Some(mem.fd()), true).unwrap();
        send(a.as_raw_fd(), b"second", None, true).unwrap();
        let mut buf = vec![0u8; MAX_MESSAGE];
        let (n, fd) = recv(b.as_raw_fd(), &mut buf, true).unwrap().unwrap();
        assert_eq!(&buf[..n], b"hello");
        let theirs = SharedMemory::map(fd.unwrap(), 4096, false).unwrap();
        assert_eq!(theirs.bytes()[100], 42);
        mem.bytes_mut()[100] = 7;
        assert_eq!(theirs.bytes()[100], 7, "the same memory, not a copy");
        let (n, fd) = recv(b.as_raw_fd(), &mut buf, true).unwrap().unwrap();
        assert_eq!(&buf[..n], b"second");
        assert!(fd.is_none());
        assert_eq!(recv(b.as_raw_fd(), &mut buf, false).unwrap_err().kind(), io::ErrorKind::WouldBlock);
        drop(a);
        assert!(recv(b.as_raw_fd(), &mut buf, true).unwrap().is_none(), "closed");
    }

    #[test]
    fn a_mapping_larger_than_its_memory_is_refused() {
        let mem = SharedMemory::create("agora-test", 4096).unwrap();
        let dup = unsafe { OwnedFd::from_raw_fd(libc::dup(mem.fd())) };
        assert!(SharedMemory::map(dup, 8192, false).is_err());
    }
}
