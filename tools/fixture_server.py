"""Serves a folder of test pages on the loopback for the world browser's checks and tools
(tests/world_browser_test.gd, tools/screen_hd.gd, tools/bench.gd, tools/browser_check.gd, tools/screen_audio_check.gd):

    python3 tools/fixture_server.py <port> <folder> [<log>]

With <log>, each request is appended to that file as a line "<path>\t<Cookie header>" (tests/agent_screens_test.gd:
what reached which server, with which cookies, from which browser profile).

It goes when the Godot run that started it goes, however that run ends (a failed assert, a timeout's kill, a crash):
the kernel signals it when its parent exits (Linux's PR_SET_PDEATHSIG), and it also checks every second. A server left
behind once held a GPU slot's lock for an hour.
"""
import ctypes
import functools
import http.server
import os
import signal
import sys
import threading
import time


def main() -> None:
    port, folder = int(sys.argv[1]), sys.argv[2]
    QuietHandler.log_path = sys.argv[3] if len(sys.argv) > 3 else ""
    parent = os.getppid()
    try:
        # PR_SET_PDEATHSIG = 1: SIGTERM when the parent exits.
        ctypes.CDLL(None, use_errno=True).prctl(1, signal.SIGTERM, 0, 0, 0)
    except (OSError, AttributeError):
        pass
    if os.getppid() != parent:
        return

    def watch() -> None:
        while os.getppid() == parent:
            time.sleep(1.0)
        os._exit(0)

    threading.Thread(target=watch, daemon=True).start()
    handler = functools.partial(QuietHandler, directory=folder)
    with http.server.ThreadingHTTPServer(("127.0.0.1", port), handler) as server:
        server.serve_forever()


class QuietHandler(http.server.SimpleHTTPRequestHandler):
    log_path = ""

    def log_message(self, format, *args) -> None:  # noqa: A002 (the base class's name)
        pass

    def send_head(self):
        if self.log_path:
            with open(self.log_path, "a", encoding="utf-8") as log:
                log.write(f"{self.path}\t{self.headers.get('Cookie', '')}\n")
        return super().send_head()


if __name__ == "__main__":
    main()
