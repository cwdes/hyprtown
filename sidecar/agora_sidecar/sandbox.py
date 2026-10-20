"""Running code a model wrote, with the doors shut.

Builder's checks run Godot on the task's worktree, and Godot runs the world scripts the helpers
wrote. Those scripts can call anything GDScript can: files, processes, sockets, the desktop. So the
checks run under macOS's sandbox (Seatbelt, via sandbox-exec) with a profile that:

- denies all network access;
- denies writing anywhere except the worktree and the run's output folder (which holds a throwaway
  home and temp folder: not even the shared per-user temp and cache folders other apps use);
- denies reading the user's home folder except those same places (so no keys, no ~/.agent-agora,
  no other contractors' transcripts), and never lets anything write a path segment named .git;
- denies reading the shared temp folders and other disks the same way (SHARED_PLACES: other
  programs keep their files there, Claude Code its session transcripts);
- denies starting other programs, sending Apple Events and asking LaunchServices to open things
  (which is how a sandboxed process would otherwise get Terminal to run a script for it);
- denies signalling any process but itself, so it cannot stop or kill the user's other programs;
- denies the clipboard (the pasteboard's Mach services);
- starts Godot with an empty environment apart from a few harmless variables, so the Agora
  server's own API key is not inherited.

Renders and previews need a window, which needs narrow openings, only for windowed runs: the app
may check in with LaunchServices (asking it to open anything stays denied: lsopen), and it may
write the Metal shader cache of a private copy of Godot (sandboxed_godot), never the user's own,
and look up the details of the per-user cache folder that cache sits in (not what else is there).

On Linux the same calls run under bubblewrap instead, with the same guarantees or stricter, each mapped
and tested in sandbox_linux.py. Anywhere else, or when bubblewrap cannot make a sandbox, `available()` is
False and the checks and windowed runs say they did not run; nothing runs unsandboxed.
"""
from __future__ import annotations

import asyncio
import json
import os
import shutil
import signal
import subprocess
import sys
import threading
import time
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path

from . import sandbox_linux
from .store import agora_home

MAC_GODOT = "/Applications/Godot.app/Contents/MacOS/Godot"


def _installed_godot() -> str:
    """The macOS app; on Linux the real file behind `godot` on the PATH (tools/godot_path.sh), never a launcher
    such as mise's shim, which would need programs the sandbox does not have."""
    if sys.platform == "darwin":
        return MAC_GODOT
    found = shutil.which("godot")
    real = os.path.realpath(found) if found else ""
    return real if real and "godot" in os.path.basename(real).lower() else MAC_GODOT


GODOT = Path(os.environ.get("AGORA_GODOT", _installed_godot()))


def _installed_blender() -> str:
    """Blender for the Mason's sandboxed builds (DECISIONS 187): $AGORA_BLENDER, else the real file behind `blender` on
    the PATH or ~/.local/bin/blender (tools/blender/build.sh looks in the same places). Its whole folder (its own
    Python and libraries) is bound read-only into the sandbox; never the home folder or a folder holding it."""
    found = os.environ.get("AGORA_BLENDER") or shutil.which("blender") or str(Path.home() / ".local" / "bin" / "blender")
    real = os.path.realpath(found)
    return real if os.path.isfile(real) else ""


BLENDER = Path(_installed_blender()) if _installed_blender() else None


def blender_problem() -> str:
    """Why the Mason's Blender builds can't run here, or "": only on Linux, under bubblewrap, with Blender installed.
    Where they can't, they say so and the change's models aren't built; nothing runs unsandboxed."""
    if not sys.platform.startswith("linux"):
        return "the Mason's Blender builds run only on Linux, under bubblewrap"
    problem = sandbox_linux.problem()
    if problem:
        return f"bubblewrap's sandbox can't run ({problem})"
    if BLENDER is None or not BLENDER.is_file():
        return "Blender isn't installed (set AGORA_BLENDER, or put `blender` on the PATH)"
    folder = BLENDER.parent
    home = Path.home().resolve()
    if folder == home or home.is_relative_to(folder):
        return f"Blender's folder {folder} holds the home folder, which the sandbox never opens"
    return ""
SANDBOX_EXEC = Path("/usr/bin/sandbox-exec")
# Windowed runs use a private copy of Godot under this id, so its GPU shader cache is its own.
ISOLATED_ID = "org.agentagora.sandboxed-godot"
_COPY_LOCK = threading.Lock()


def available() -> bool:
    if sys.platform == "darwin":
        return SANDBOX_EXEC.exists() and GODOT.exists()
    return sys.platform.startswith("linux") and GODOT.exists() and not sandbox_linux.problem()


def isolates() -> bool:
    """Whether this machine's sandbox itself works, Godot or not (macOS: sandbox-exec; Linux: bubblewrap)."""
    if sys.platform == "darwin":
        return SANDBOX_EXEC.exists()
    return sys.platform.startswith("linux") and not sandbox_linux.problem()


def missing() -> str:
    """What the checks and windowed runs need and this machine lacks, for "... need <missing()>"."""
    if sys.platform == "darwin" or not sys.platform.startswith("linux"):
        return "macOS's sandbox and Godot at " + str(GODOT)
    problem = sandbox_linux.problem()
    if problem:
        return f"bubblewrap's sandbox ({problem})"
    return "Godot at " + str(GODOT)


def window_problem() -> str:
    """Why a windowed run cannot open here, or "": on Linux, no Wayland session."""
    return sandbox_linux.window_problem() if sys.platform.startswith("linux") else ""


def _real(path: Path) -> str:
    return os.path.realpath(path)


def sandboxed_godot() -> Path:
    """The Godot that windowed runs use: a private copy of the installed app with its own bundle id.

    A window needs Metal's shader cache to be writable, or every run compiles every GPU pipeline again
    (about 100 s). That cache is keyed by bundle id, so if sandboxed code ran as the user's own Godot it
    could plant entries the user's editor and game later load. The copy is an APFS clone (instant, no
    extra disk), re-signed ad hoc once its id changes, and made again whenever the installed Godot changes.

    On Linux no copy is needed: the shader cache a window writes is a folder the sandbox chooses
    (sandbox_linux.gpu_cache), so this is the installed Godot, and source.txt records which one it is."""
    if sys.platform != "darwin":
        return _linux_godot()
    source = next((p for p in GODOT.parents if p.suffix == ".app"), None)
    if source is None:
        raise RuntimeError(f"Windowed runs need Godot inside an .app bundle; {GODOT} is not.")
    target = agora_home() / "sandbox" / "Godot.app"
    stamp = target.parent / "source.txt"
    info = GODOT.stat()
    fingerprint = f"{source} {info.st_size} {info.st_mtime_ns}"
    with _COPY_LOCK:
        if not (target.exists() and stamp.exists() and stamp.read_text() == fingerprint):
            shutil.rmtree(target, ignore_errors=True)
            target.parent.mkdir(parents=True, exist_ok=True)
            if subprocess.run(["cp", "-cR", str(source), str(target)], capture_output=True).returncode != 0:
                shutil.copytree(source, target, symlinks=True)
            subprocess.run(["xattr", "-cr", str(target)], check=True, capture_output=True)
            subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {ISOLATED_ID}",
                            str(target / "Contents" / "Info.plist")], check=True, capture_output=True)
            subprocess.run(["codesign", "--force", "--deep", "--sign", "-", str(target)], check=True, capture_output=True)
            stamp.write_text(fingerprint)
    return target / GODOT.relative_to(source)


def _linux_godot() -> Path:
    godot = Path(os.path.realpath(GODOT))
    if not godot.is_file():
        raise RuntimeError(f"Windowed runs need Godot; {GODOT} is not there.")
    info = godot.stat()
    fingerprint = f"{godot} {info.st_size} {info.st_mtime_ns}"
    stamp = agora_home() / "sandbox" / "source.txt"
    with _COPY_LOCK:
        stamp.parent.mkdir(parents=True, exist_ok=True)
        if not (stamp.exists() and stamp.read_text() == fingerprint):
            stamp.write_text(fingerprint)
    return godot


def gpu_cache() -> Path:
    """The sandboxed copy's own Metal shader cache folder."""
    cache = subprocess.run(["getconf", "DARWIN_USER_CACHE_DIR"], capture_output=True, text=True).stdout.strip()
    folder = Path(os.path.realpath(cache)) / ISOLATED_ID
    folder.mkdir(parents=True, exist_ok=True)
    return folder


def _q(path: Path | str) -> str:
    """An SBPL string literal; paths are quoted exactly like JSON strings."""
    return json.dumps(str(path))


# Places other programs keep their files, closed to reads like the home folder: the shared temp folder (Claude
# Code keeps its session transcripts under /private/tmp, for one), the per-user temp and cache folders, and every
# other disk. The run's own folders are opened again by name.
SHARED_PLACES = ("/private/tmp", "/private/var/folders", "/Volumes")
# The clipboard, and Handoff's copy of it on the user's other devices.
PASTEBOARD = ('(global-name-regex #"^com\\.apple\\.pasteboard\\.")'
              ' (global-name "com.apple.coreservices.uauseractivitypasteboardclient.xpc")')


def profile(*, writable: list[Path], readable: list[Path], executables: list[Path], home: Path,
            window: bool = False, looked_up: list[Path] = ()) -> str:
    """`looked_up`: folders whose own details (that they exist, their owner and dates; not what is in them) may
    be read inside the closed places. A window needs one: see run()."""
    write_rules = " ".join(f"(subpath {_q(_real(p))})" for p in writable)
    read_rules = " ".join(f"(subpath {_q(_real(p))})" for p in readable + writable)
    closed = " ".join(f"(subpath {_q(place)})" for place in (_real(home), *SHARED_PLACES))
    lines = [
        "(version 1)",
        "(allow default)",
        "(deny network*)",
        "(deny appleevent-send)",
        '(deny mach-lookup (global-name "com.apple.coreservices.launchservicesd")'
        ' (global-name "com.apple.coreservices.appleevents") (global-name-regex #"^com\\.apple\\.lsd\\."))',
        f"(deny mach-lookup {PASTEBOARD})",
        # A window needs the app to check in with LaunchServices first (AppKit aborts otherwise). Check-in
        # only: asking LaunchServices to open a file, URL or app is the lsopen operation, still denied.
        *(['(allow mach-lookup (global-name "com.apple.coreservices.launchservicesd"))', "(deny lsopen)"]
          if window else []),
        # Signals only to itself: nothing inside may stop, pause or kill the user's other programs.
        "(deny signal)",
        "(allow signal (target self))",
        "(deny process-exec)",
        *(f"(allow process-exec (literal {_q(_real(p))}))" for p in executables),
        '(deny file-write* (subpath "/"))',
        f'(allow file-write* {write_rules} (literal "/dev/null") (literal "/dev/tty") (regex #"^/dev/ttys[0-9]+$"))',
        f"(deny file-read* {closed})",
        f"(allow file-read* {read_rules})",
        *(f"(allow file-read-metadata (literal {_q(_real(p))}))" for p in looked_up),
        # Later rules win: nothing inside the sandbox may create or rewrite anything git reads.
        '(deny file-write* (regex #"/\\.git(/|$)"))',
    ]
    return "\n".join(lines) + "\n"


@dataclass
class Result:
    code: int
    output: str
    seconds: float
    timed_out: bool = False
    done: bool = False  # it printed the done marker it was given


EXIT_GRACE = 8.0


async def run(argv: list[str], *, cwd: Path, out: Path, name: str, writable: list[Path], readable: list[Path],
              timeout: float, extra_env: dict | None = None, home: Path | None = None, window: bool = False,
              done_marker: str = "", render: bool = False) -> Result:
    """Run argv (argv[0] must be the only executable) under the sandbox; log to out/<name>.log.
    `window` lets it open a window (renders, previews); everything else stays denied. Once the process
    prints `done_marker` it has EXIT_GRACE seconds to exit before it is stopped: a windowed Godot can
    stall on its way out while macOS withholds drawing from a window it considers hidden.
    `render` (Linux, Blender only): the GPU's render nodes for headless renders, with no display."""
    out.mkdir(parents=True, exist_ok=True)
    scratch_home = out / "home"
    temp = out / "tmp"
    scratch_home.mkdir(exist_ok=True)
    temp.mkdir(exist_ok=True)
    if sys.platform != "darwin":
        return await _run_linux(argv, cwd=cwd, out=out, name=name, writable=writable, readable=readable,
                                timeout=timeout, extra_env=extra_env, home=home, window=window, done_marker=done_marker,
                                render=render)
    if render:
        raise RuntimeError("Blender's sandboxed renders run only on Linux.")
    executable = Path(argv[0])
    # Godot reads its own app bundle; a plain binary only its folder. Never a parent of the home folder.
    bundle = next((p for p in executable.parents if p.suffix == ".app"), executable.parent)
    looked_up: list[Path] = []
    if window:
        if _real(bundle) != _real(agora_home() / "sandbox" / "Godot.app"):
            raise ValueError("Windowed runs must use sandboxed_godot(), never the user's own Godot.")
        cache = gpu_cache()
        writable = [*writable, cache]
        # Metal checks the per-user cache folder itself before it uses the copy's cache inside it; without
        # that, every window compiles every GPU pipeline again (about 200 s). Its details only, not its contents.
        looked_up = [cache.parent]
    rules = profile(writable=[*writable, out], readable=[*readable, bundle], executables=[executable],
                    home=home or Path.home(), window=window, looked_up=looked_up)
    profile_path = out / f"{name}.sb"
    profile_path.write_text(rules, encoding="utf-8")
    env = _environment(out, extra_env)
    return await _supervise([str(SANDBOX_EXEC), "-f", str(profile_path), *argv], cwd=cwd, env=env, out=out,
                            name=name, timeout=timeout, done_marker=done_marker)


def _environment(out: Path, extra_env: dict | None) -> dict:
    """All a sandboxed run's environment: a throwaway home and temp folder in out, and no Agora server."""
    scratch_home = out / "home"
    return {"HOME": str(scratch_home), "TMPDIR": str(out / "tmp"), "PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8",
            "AGORA_HOME": str(scratch_home / ".agent-agora"), "AGORA_PORT": "1", **(extra_env or {})}


async def _run_linux(argv: list[str], *, cwd: Path, out: Path, name: str, writable: list[Path],
                     readable: list[Path], timeout: float, extra_env: dict | None, home: Path | None, window: bool,
                     done_marker: str, render: bool = False) -> Result:
    """run() under bubblewrap (sandbox_linux.py). It refuses, never runs unsandboxed, if bwrap cannot."""
    problem = sandbox_linux.problem()
    if problem:
        raise RuntimeError(f"The sandbox cannot run: {problem}.")
    gpu, gate = None, None
    if render:
        if window or BLENDER is None or os.path.realpath(argv[0]) != os.path.realpath(BLENDER):
            raise ValueError("Headless GPU runs are for the sandboxed Blender only.")
        gpu = agora_home() / "sandbox" / "blender-gpu-cache"
        gpu.mkdir(parents=True, exist_ok=True)
    if window:
        if os.path.realpath(argv[0]) != os.path.realpath(GODOT):
            raise ValueError("Windowed runs must use sandboxed_godot(), never another program.")
        problem = sandbox_linux.window_problem()
        if problem:
            raise RuntimeError(problem + ".")
        gpu = sandbox_linux.gpu_cache(agora_home())
    folders = [*writable, out, *([gpu] if gpu else [])]
    before = await asyncio.to_thread(sandbox_linux.git_entries, folders)
    made: list[str] = []
    try:
        if window:
            gate = sandbox_linux.WaylandGate(sandbox_linux.compositor())
        command = sandbox_linux.command(argv, cwd=cwd, writable=[*writable, out], readable=readable,
                                        env=_environment(out, extra_env), home=home or Path.home(), window=window,
                                        gpu=gpu, wayland=gate.path if gate else "", render=render)
        result = await _supervise(command, cwd=cwd, env={}, out=out, name=name, timeout=timeout,
                                  done_marker=done_marker, stdin=subprocess.DEVNULL)
    finally:
        # Also when the run is stopped. When bwrap has exited, so has everything in its PID namespace; when it was
        # killed, --die-with-parent takes the rest down with it.
        if gate:
            gate.close()
        made = sandbox_linux.remove_new_git(folders, before)
    if made:
        shown = ", ".join(made[:3]) + (f" and {len(made) - 3} more" if len(made) > 3 else "")
        result.output += (f"\nERROR: the sandboxed code made a .git ({shown}); nothing in the sandbox may, "
                          "so it was removed and the run failed.\n")
        result.code = result.code or 1
        (out / f"{name}.log").write_text(result.output, encoding="utf-8")
    return result


async def _supervise(command: list[str], *, cwd: Path, env: dict, out: Path, name: str, timeout: float,
                     done_marker: str, stdin=None, pass_fds: tuple[int, ...] = (),
                     redact: Callable[[str], str] | None = None) -> Result:
    """Start the sandbox's command and watch it: its output into out/<name>.log, its time limit and done marker.
    `pass_fds`: what the command reads besides its stdin (a desk's keys for bwrap's --args, DECISIONS 222); `redact`:
    what its output may not show (those keys), applied before the log is written or anyone is told."""
    started = time.monotonic()
    process = await asyncio.create_subprocess_exec(
        *command, cwd=cwd, env=env, stdin=stdin, pass_fds=pass_fds,
        stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.STDOUT, start_new_session=True)
    # Read as it arrives, so a run that is stopped still leaves everything it printed.
    chunks: list[bytes] = []
    marked = asyncio.Event()
    marker = done_marker.encode()

    async def pump() -> None:
        while data := await process.stdout.read(65536):
            chunks.append(data)
            if marker and marker in b"".join(chunks[-2:]):
                marked.set()

    reader = asyncio.create_task(pump())
    ended = asyncio.create_task(process.wait())
    timed_out = False
    try:
        waits = [ended, asyncio.create_task(marked.wait())] if marker else [ended]
        _, pending = await asyncio.wait(waits, timeout=timeout, return_when=asyncio.FIRST_COMPLETED)
        for task in pending:
            if task is not ended:
                task.cancel()
        if not ended.done() and marked.is_set():
            _, still = await asyncio.wait([ended], timeout=EXIT_GRACE)
            if still:
                _kill(process)
        elif not ended.done():
            timed_out = True
            _kill(process)
        await ended
    except asyncio.CancelledError:
        _kill(process)
        reader.cancel()
        raise
    try:
        await asyncio.wait_for(reader, 5)
    except asyncio.TimeoutError:
        reader.cancel()
    output = b"".join(chunks).decode("utf-8", errors="replace")
    if redact is not None:
        output = redact(output)
    (out / f"{name}.log").write_text(output, encoding="utf-8")
    return Result(process.returncode if process.returncode is not None else -1, output,
                  time.monotonic() - started, timed_out, marked.is_set())


def _kill(process: asyncio.subprocess.Process) -> None:
    try:
        os.killpg(process.pid, signal.SIGKILL)
    except (ProcessLookupError, PermissionError):
        pass
