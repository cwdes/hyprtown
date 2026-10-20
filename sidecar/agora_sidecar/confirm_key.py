"""The confirm key's client (DECISIONS 272): Super+Y confirms the one confirmation waiting outside the game.

The owner's desktop runs this when they press the key (Hyprland: an `o.bind("SUPER + Y", …)` line in
your Hyprland bindings file; the line to paste is in SETUP.md). It connects to the Agora
server's socket in a private folder under $XDG_RUNTIME_DIR, asks once, prints the answer and exits. The server checks
who is asking (the same user, never the game or a program it started: outside.Shortcut), decides, and posts its answer
as a desktop notification itself. Nothing here decides anything, holds a code or reads a record.

Run it as `python3 -I <this file>` (no PYTHON* variables, no user site, nothing imported from the working folder or
this file's folder), or as `agora-sidecar --confirm`. Standard library only, so it starts at once. Exit status 0 when
something was confirmed, 1 otherwise. AGORA_PORT picks the server (default 8765); the socket is
$XDG_RUNTIME_DIR/agent-agora/confirm-<port>.sock.

Enforcement code (DECISIONS 68): it runs outside every sandbox whenever the owner presses the key, so a change here
waits for the owner's review.
"""
import html
import json
import os
import shutil
import socket
import subprocess
import sys

FOLDER = "agent-agora"  # under $XDG_RUNTIME_DIR, 0700 (the server makes it)
DEFAULT_PORT = 8765
TIMEOUT = 30.0  # deciding may take a moment (a merge's checks start); the server answers once it has
REQUEST = b"confirm\n"
MOST = 8192  # an answer is one short line


def socket_path(port: int | None = None, environ=None) -> str:
    """Where the server on `port` (AGORA_PORT, else 8765) listens; "" without a runtime folder (macOS)."""
    environ = os.environ if environ is None else environ
    runtime = environ.get("XDG_RUNTIME_DIR", "")
    if not runtime.startswith("/"):
        return ""
    if port is None:
        try:
            port = int(environ.get("AGORA_PORT") or DEFAULT_PORT)
        except ValueError:
            port = DEFAULT_PORT
    return os.path.join(runtime, FOLDER, f"confirm-{port}.sock")


def ask(path: str, timeout: float = TIMEOUT) -> tuple[bool | None, str]:
    """Asks the server once. (True, words) when something was confirmed, (False, words) when nothing was, as the
    server said it; (None, why) when the server couldn't be reached or answered nothing readable."""
    if not path:
        return None, "There is no runtime folder ($XDG_RUNTIME_DIR), so the Hyprtown server can't be reached."
    data = b""
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as sock:
            sock.settimeout(timeout)
            sock.connect(path)
            sock.sendall(REQUEST)
            while len(data) < MOST:
                chunk = sock.recv(4096)
                if not chunk:
                    break
                data += chunk
    except (FileNotFoundError, ConnectionRefusedError):
        return None, "The Hyprtown server isn't running, or its confirm key is off."
    except socket.timeout:
        return None, "The Hyprtown server didn't answer in time."
    except OSError as error:
        return None, f"Couldn't reach the Hyprtown server: {error.strerror or error}"
    try:
        answer = json.loads(data.decode("utf-8", "replace").strip() or "null")
    except ValueError:
        answer = None
    if not isinstance(answer, dict) or not isinstance(answer.get("words"), str):
        return None, "The Hyprtown server's answer wasn't readable."
    return answer.get("ok") is True, answer["words"][:400]


def notify(words: str) -> None:
    """When the server couldn't be reached it can't say so on the desktop: this says it instead (no buttons)."""
    notifier = shutil.which("notify-send")
    if not notifier:
        return
    try:
        subprocess.run([notifier, "--app-name=Hyprtown", "--", "Hyprtown", html.escape(words, quote=False)],
                       stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5,
                       check=False)
    except (OSError, subprocess.TimeoutExpired):
        pass


def main(argv: list[str] | None = None) -> int:
    ok, words = ask(socket_path())
    print(words)
    if ok is None:
        notify(words)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
