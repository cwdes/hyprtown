"""Builder's sandbox on Linux: bubblewrap (bwrap), with the guarantees of the macOS profile or stricter.

sandbox.py runs code a model wrote under macOS's Seatbelt profile. On Linux the same calls run it under
bubblewrap: the process starts in new user, mount, PID, network, IPC, UTS and cgroup namespaces whose
root is an empty in-memory folder holding only what is bound into it, made read-only once everything is
bound. Each guarantee of the macOS profile, and what gives it here (tests in test_sandbox_linux.py:
LinuxSandboxTests run a probe in the real sandbox, LinuxBindsTests check the command line, WaylandGateTests
the gate, FailsClosedTests what happens without bubblewrap, LinuxGodotTests a real Godot window):

- No network (macOS: deny network*). A network namespace of its own with only a loopback device, so no
  route anywhere, and no abstract Unix sockets of the desktop either (an X server's, for one).
  Tested: a connection to 1.1.1.1:443 fails inside.
- Writes only to the worktree and the run's output folder, which holds a throwaway home and temp folder
  (macOS: deny file-write* except those). Nothing else is bound writable: the system folders and the
  folders a run may read are bound read-only, the root is read-only and there is no /tmp (TMPDIR is the
  run's temp folder). The one other writable place is bwrap's own /dev, a few device nodes in memory
  that vanish with the run. Tested: a file beside the worktree, in a read-only folder and in /usr/lib
  cannot be written; the worktree and the output folder can.
- No reads of the home folder, the shared temp folders or other disks (macOS: deny file-read* of the home
  folder and SHARED_PLACES). Stricter: nothing is there unless it is bound. The real home folder, /tmp,
  /var/tmp, /dev/shm, $XDG_RUNTIME_DIR (the D-Bus, PipeWire, keyring, gnupg and Hyprland sockets), /mnt,
  /media, /run and /var do not exist inside. The only paths under the home folder are the ones a run
  names (the worktree, its output folder, the repository's assets/external) and the Godot binary itself,
  bound as a single file; the home folder itself, or a folder holding it, is refused. Tested: files in the
  real home folder, the shared /tmp and /dev/shm cannot be read, the home folder lists empty and the real
  $XDG_RUNTIME_DIR is not there.
- Never writes a path segment named .git (macOS: deny file-write* on /.git(/|$)). The worktree's own .git
  (the file that says where its repository is) is bound read-only over itself, so it cannot be written,
  removed or renamed. A .git made anywhere else in a writable folder cannot be stopped by a bind, so the
  run looks for one afterwards: it is removed and the run fails with an ERROR line (checks.errors counts
  it). The server's own git never looks there anyway (workspace.py passes --git-dir). Tested: writing
  the worktree's .git fails; a .git made in a subfolder is gone afterwards and the run failed.
- No other programs (macOS: deny process-exec except the one executable). The only program bound is the
  executable the run names, as one file; /usr/bin, /bin, /sbin, /usr/local and /opt are not there, so
  there is no shell and nothing else to start. Not as strict as Seatbelt in one way: the shared
  libraries in /usr/lib are readable (Godot loads them), and a program can be run through the dynamic
  loader. Whatever runs that way is still inside every namespace here, with the same mounts, no network
  and no way out (below). Tested: /usr/bin/true and /bin/sh cannot be started.
- No Apple Events, LaunchServices or other ways to have something outside start a program (macOS: deny
  appleevent-send, the LaunchServices and Apple Events Mach services, lsopen). The Linux ways are the
  D-Bus session bus (systemd --user, portals), the compositor's IPC socket (`hyprctl dispatch exec`) and
  synthetic input through the compositor; none of their sockets exists inside, and the Wayland gate
  below hides the protocols for synthetic input. `--new-session` stops TIOCSTI typing into the terminal
  it came from. Tested: the D-Bus and Hyprland sockets are absent.
- No signals to other programs (macOS: deny signal except to itself). A PID namespace of its own: no
  other process is visible or reachable; it may still signal itself. Tested: kill -0 and kill -KILL on
  a bystander fail, and the bystander lives.
- No clipboard (macOS: deny the pasteboard's Mach services). Headless runs have no display at all.
  Windowed runs see the compositor only through the Wayland gate, which hides wl_data_device_manager,
  the primary selection and the data-control protocols, so a window cannot read or set the clipboard,
  or take part in drag and drop. Tested in WaylandGateTests and, with a real compositor, by Godot's
  DisplayServer.clipboard_get() coming back empty.
- An empty environment apart from a few harmless variables (macOS: env= the same list). `--clearenv`,
  then the same variables the macOS path sets (and PWD, which bwrap sets); bwrap itself is started with an
  empty environment. Tested: an API key, Telegram token, Gmail password, GH_TOKEN, DBUS_SESSION_BUS_ADDRESS,
  SSH_AUTH_SOCK, DISPLAY and WAYLAND_DISPLAY in the server's environment are absent; only the expected
  names are there.
- Windowed runs only (macOS: check in with LaunchServices, write the private copy's Metal shader cache,
  look up the per-user cache folder's details). A window here needs: the GPU's render nodes
  (/dev/dri/renderD*, not the card nodes that drive displays), read-only /sys (to find the GPU), the
  Vulkan driver manifests and keyboard and libdrm data under /usr/share, and the Wayland gate's socket
  as the only display (DISPLAY is unset and X11 is unreachable, so Godot is told to use Wayland). Its
  shader cache (Mesa's) is a private folder, ~/.agent-agora/sandbox/gpu-cache, never the user's own
  ~/.cache, the counterpart of the macOS private Godot copy's cache. Headless runs get none of these.
  Only Godot may open a window. Tested: the command line of each kind of run; a real window draws on
  Wayland, reads an empty clipboard, cannot change the user's, and fills only the private cache.

Beyond the macOS profile: capabilities are dropped, no further user namespaces can be made inside
(--disable-userns), the sandbox dies with the server (--die-with-parent), and stdin is /dev/null.

No seccomp filter: everything above is namespaces and mounts, each pinned by a test; a filter would add
a second layer only if it were tested as carefully, which it is not yet.

The Wayland gate (WaylandGate): the compositor's own socket would give a window every protocol the
compositor offers, including virtual keyboards and pointers (typing into the user's terminal), screen
capture and the clipboard. So a windowed run gets a socket of its own whose far end is this server: it
passes the bytes and file descriptors both ways but shows the client only the globals in
WAYLAND_GLOBALS (an allowlist; anything new is hidden until added) and closes the connection if the
client asks for any other. It reads only message headers, registry events and binds.

`problem()` says why the sandbox cannot run here (bwrap missing, or user namespaces disabled), and while
it says anything the checks and windowed runs say they did not run; nothing ever runs unsandboxed.
"""
from __future__ import annotations

import os
import re
import shutil
import socket
import stat
import struct
import subprocess
import tempfile
import threading
from pathlib import Path

BWRAP = Path("/usr/bin/bwrap")
INSTALL = "install bubblewrap: sudo pacman -S bubblewrap"
TRUE = Path("/usr/bin/true")
# Where the sandbox sees the gate's socket.
RUNTIME = "/run/agora"
WAYLAND_NAME = "wayland-0"

# The namespaces and the bare minimum around them, for every run.
BASE = ("--unshare-all", "--unshare-user", "--disable-userns", "--cap-drop", "ALL", "--die-with-parent",
        "--new-session", "--clearenv", "--proc", "/proc", "--dev", "/dev")
# Read-only system files every run needs: shared libraries and the loader's cache, fonts and their settings.
SYSTEM = ("/usr/lib", "/etc/ld.so.cache", "/etc/fonts", "/usr/share/fonts", "/usr/share/fontconfig",
          "/var/cache/fontconfig")
# /lib, /lib64 and /usr/lib64: links to /usr/lib on Arch; bound read-only where they are real folders.
LIB_LINKS = ("/lib", "/lib64", "/usr/lib64")
# A window also needs: the hardware's description (to find the GPU), the Vulkan drivers' manifests, the
# keyboard layouts and compose tables, and libdrm's names for AMD GPUs.
WINDOW_SYSTEM = ("/sys", "/usr/share/vulkan", "/usr/share/X11", "/usr/share/xkeyboard-config-2",
                 "/usr/share/libdrm", "/usr/share/glvnd", "/usr/share/drirc.d")

# The Wayland globals a window may see: drawing, a window, input while it has focus, outputs and timing.
# Not the clipboard or drag and drop (wl_data_device_manager, primary selection, data control), screen
# capture, virtual keyboards or pointers, input methods, other windows' handles, layer shells, locks,
# shortcut inhibitors or anything else that reaches beyond its own window.
WAYLAND_GLOBALS = frozenset({
    "wl_compositor", "wl_subcompositor", "wl_shm", "wl_seat", "wl_output", "wl_drm",
    "xdg_wm_base", "zxdg_output_manager_v1", "zxdg_decoration_manager_v1", "xdg_toplevel_icon_manager_v1",
    "zwp_linux_dmabuf_v1", "wp_linux_drm_syncobj_manager_v1", "wp_presentation", "wp_viewporter",
    "wp_fractional_scale_manager_v1", "wp_cursor_shape_manager_v1", "wp_single_pixel_buffer_manager_v1",
    "wp_tearing_control_manager_v1", "wp_fifo_manager_v1", "wp_commit_timing_manager_v1",
    "wp_color_manager_v1", "wp_color_representation_manager_v1", "wp_content_type_manager_v1",
    "wp_alpha_modifier_v1", "zwp_relative_pointer_manager_v1", "zwp_pointer_constraints_v1",
    "zwp_pointer_gestures_v1",
})

_works = False


def problem() -> str:
    """Why bubblewrap cannot sandbox anything here, or "" when it can. A failure is checked again next time."""
    global _works
    if _works:
        return ""
    if not BWRAP.exists():
        return f"bubblewrap is not installed; {INSTALL}"
    if not TRUE.exists():
        return f"{TRUE} is missing, so the sandbox could not be tried"
    try:
        probe = subprocess.run([str(BWRAP), *BASE, *_system(), "--ro-bind", str(TRUE), str(TRUE), "--", str(TRUE)],
                               capture_output=True, text=True, timeout=20, env={}, stdin=subprocess.DEVNULL)
    except (OSError, subprocess.TimeoutExpired) as error:
        return f"bubblewrap could not be started ({error})"
    if probe.returncode != 0:
        said = (probe.stderr or probe.stdout).strip().splitlines()
        return ("bubblewrap cannot make a sandbox here; unprivileged user namespaces may be disabled "
                f"(bwrap said: {said[-1][:200] if said else probe.returncode})")
    _works = True
    return ""


def compositor() -> str:
    """The user's Wayland socket, or "" when the server has none."""
    display = os.environ.get("WAYLAND_DISPLAY", "")
    runtime = os.environ.get("XDG_RUNTIME_DIR", "")
    if not display:
        return ""
    path = display if display.startswith("/") else (os.path.join(runtime, display) if runtime else "")
    try:
        return path if path and socket_exists(path) else ""
    except OSError:
        return ""


def socket_exists(path: str) -> bool:
    return stat.S_ISSOCK(os.stat(path).st_mode)


def window_problem() -> str:
    if not compositor():
        return ("Windowed runs on Linux need a Wayland session, and the Hyprtown server has none "
                "(WAYLAND_DISPLAY and XDG_RUNTIME_DIR); start it from the desktop session")
    return ""


def gpu_cache(home: Path) -> Path:
    """The sandbox's own GPU shader cache (Mesa's), shared by its windowed runs and nothing else."""
    folder = home / "sandbox" / "gpu-cache"
    folder.mkdir(parents=True, exist_ok=True)
    return folder


def _system(window: bool = False) -> list[str]:
    """`window`: what a GPU needs (the render nodes, /sys, the Vulkan manifests), for a window or for Blender's
    headless renders (blender_command)."""
    args: list[str] = []
    for place in LIB_LINKS:
        if os.path.islink(place):
            args += ["--symlink", os.readlink(place), place]
        elif os.path.isdir(place):
            args += ["--ro-bind", place, place]
    for place in (*SYSTEM, *(WINDOW_SYSTEM if window else ())):
        args += ["--ro-bind-try", place, place]
    if window:
        for node in sorted(Path("/dev/dri").glob("renderD*")):
            args += ["--dev-bind", str(node), str(node)]
    return args


def _within(path: str, folder: str) -> bool:
    return path == folder or path.startswith(folder.rstrip("/") + "/")


def binds(*, executable: Path, writable: list[Path], readable: list[Path], home: Path) -> list[str]:
    """The bind arguments for a run's own paths: each at its own path, parents before children so each
    keeps its own mode, then each writable folder's .git bound read-only over itself."""
    homes = {os.path.realpath(home), os.path.realpath(Path.home())}
    modes: dict[str, str] = {}
    for paths, mode in ((readable, "--ro-bind-try"), (writable, "--bind")):
        for path in paths:
            for shown in {os.path.abspath(path), os.path.realpath(path)}:
                if any(_within(place, shown) for place in homes) or shown == "/":
                    raise ValueError(f"The sandbox never opens the home folder or a folder holding it: {shown}")
                modes[shown] = mode if mode == "--bind" else modes.get(shown, mode)
    args: list[str] = []
    for shown in sorted(modes, key=lambda p: (p.count("/"), p)):
        args += [modes[shown], os.path.realpath(shown), shown]
    for path in writable:
        dot_git = os.path.join(os.path.abspath(path), ".git")
        if os.path.islink(dot_git):
            raise ValueError(f"{dot_git} is a link; the sandbox will not run there")
        if os.path.lexists(dot_git):
            for shown in {dot_git, os.path.realpath(dot_git)}:
                args += ["--ro-bind", os.path.realpath(dot_git), shown]
    real = os.path.realpath(executable)
    args += ["--ro-bind", real, real]
    return args


def command(argv: list[str], *, cwd: Path, writable: list[Path], readable: list[Path], env: dict,
            home: Path, window: bool = False, gpu: Path | None = None, wayland: str = "",
            render: bool = False) -> list[str]:
    """The whole bwrap command line for argv (argv[0] the only program). `render`: the GPU's render nodes without a
    window (Blender's headless renders, DECISIONS 187); no display of any kind."""
    executable = Path(os.path.realpath(argv[0]))
    if not executable.is_file():
        raise ValueError(f"{argv[0]} is not a program")
    args = [str(BWRAP), *BASE, *_system(window or render)]
    args += binds(executable=executable, writable=[*writable, *([gpu] if gpu else [])], readable=readable, home=home)
    variables = dict(env)
    if render and gpu:
        variables["MESA_SHADER_CACHE_DIR"] = str(gpu)
    if window:
        if not wayland:
            raise ValueError("A windowed run needs the Wayland gate's socket")
        args += ["--perms", "0700", "--dir", RUNTIME, "--bind", wayland, f"{RUNTIME}/{WAYLAND_NAME}"]
        variables.update({"XDG_RUNTIME_DIR": RUNTIME, "WAYLAND_DISPLAY": WAYLAND_NAME,
                          **({"MESA_SHADER_CACHE_DIR": str(gpu)} if gpu else {})})
    # The root is an in-memory folder holding the mount points; read-only, so the only writable places are the
    # folders bound writable (and /dev, bwrap's own small in-memory folder of device nodes).
    args += ["--remount-ro", "/"]
    for key, value in variables.items():
        args += ["--setenv", key, value]
    args += ["--chdir", os.path.abspath(cwd), "--", str(executable)]
    # Godot tries X11 first; there is none, so it is told to use the one display it has.
    if window:
        args += ["--display-driver", "wayland"]
    return args + list(argv[1:])


# ---- Builder's engine: the owner's Claude Code, confined (DECISIONS 137, 170) ----------------------------
#
# Not the sandbox above: Claude Code is the owner's own program, signed in with their own account, and it must
# reach Anthropic, so it keeps the network. What this adds to the CLI's own settings (claude_code.py), as the
# Agora server's own enforcement:
# - A config folder of its own (DECISIONS 171): the CLI's CLAUDE_CONFIG_DIR is a folder of the Agora server's, made
#   empty for each run (claude_code.task_config), so its settings, global config (its .claude.json, which can define
#   MCP servers), transcripts and caches are its own and none of the owner's. The one thing of the owner's in it is
#   the sign-in: the owner's .credentials.json, bound read-write as that one file over an empty file of the same name.
#   The owner's ~/.claude and ~/.claude.json are not bound at all, so a task can't read the owner's settings, hooks,
#   transcripts or MCP servers, or plant anything the owner's own (unconfined) sessions would load or start.
# - Writes only to the task's worktree (its .git bound read-only over itself), that config folder (the sign-in file
#   in it included) and a private /tmp in memory.
# - No reads of the rest of the home folder: the home folder is an empty folder in memory; no shared /tmp, /dev/shm,
#   $XDG_RUNTIME_DIR (D-Bus, keyring, compositor, SSH agent), /run, /mnt or /media; other disks aren't there.
# - No other programs: the CLI's own executable is the only program bound; /usr/bin, /bin and the rest are not
#   there (no shell, no git), as for the checks.
# - The same namespaces otherwise (user, mount, PID, IPC, UTS, cgroup; no further user namespaces), capabilities
#   dropped, a new session, dies with the server, and an environment of only the names it is given.
# Why the sign-in is bound, not copied: the server never reads it, and a refresh (Claude Code rotates the refresh token)
# lands in the owner's own file, so the owner's sessions and the task's stay on one sign-in. A copy would fork it:
# whichever side refreshed first would leave the other holding a refresh token that no longer works. Claude Code
# (2.1.289) writes the file to a temporary file and renames it over the old one; a rename over a bound file fails
# (EBUSY), and it then rewrites the file in place, which goes through the bind (test_sandbox_linux pins the EBUSY and
# the write through). When the owner's own session refreshes first, it renames a new file into ~/.claude and the task
# keeps the old one until it ends: a task whose token then expires fails saying its sign-in expired.
# Not given by this: network limited to Anthropic (bubblewrap shares the host's network or none; a filter needs a
# proxy); the CLI can read and write the sign-in file, which also holds the OAuth tokens of the owner's MCP servers,
# if any (the model's file tools can't: `--restricted` confines them to the worktree).
CLAUDE_CREDENTIALS = ".credentials.json"


def claude_sign_in(environ=None) -> Path:
    """Where the owner's own Claude Code keeps its sign-in on Linux: CLAUDE_CONFIG_DIR's .credentials.json when the
    server's environment sets one, else ~/.claude's."""
    environ = os.environ if environ is None else environ
    folder = environ.get("CLAUDE_CONFIG_DIR") or str(Path.home() / ".claude")
    return Path(os.path.abspath(folder)) / CLAUDE_CREDENTIALS


NET_SYSTEM = ("/etc/hosts", "/etc/nsswitch.conf", "/etc/host.conf", "/etc/gai.conf", "/etc/ssl", "/etc/ca-certificates",
              "/usr/share/ca-certificates", "/etc/pki", "/etc/localtime", "/usr/share/zoneinfo", "/etc/passwd",
              "/etc/group")


def claude_code_command(argv: list[str], *, worktree: Path, env: dict, config: Path, sign_in: Path | None,
                        home: Path | None = None) -> list[str]:
    """The bwrap command line that runs the owner's Claude Code (argv[0] its executable) in a task's worktree, with
    `config` (the Agora server's own folder, empty for this run) as its CLAUDE_CONFIG_DIR and `sign_in` (the owner's
    .credentials.json) bound into it. With no sign-in file nothing is bound, and the CLI says it isn't signed in."""
    home = Path(os.path.abspath(home or Path.home()))
    homes = {str(home), os.path.realpath(home)}
    executable = Path(os.path.realpath(argv[0]))
    if not executable.is_file():
        raise ValueError(f"{argv[0]} is not a program")
    root = os.path.abspath(worktree)
    if any(_within(place, root) for place in homes) or root == "/":
        raise ValueError(f"The worktree may not be the home folder or a folder holding it: {root}")
    folder = os.path.realpath(config)
    if not os.path.isdir(folder):
        raise ValueError(f"Claude Code's task config must be a folder: {folder}")
    owners = [os.path.realpath(home / ".claude"), os.path.realpath(home / ".claude.json")]
    if sign_in is not None:
        owners.append(os.path.realpath(os.path.dirname(os.path.abspath(sign_in))))
    if folder == "/" or any(_within(place, folder) for place in homes) or any(
            _within(folder, place) or _within(place, folder) for place in owners):
        raise ValueError(f"Claude Code's task config may not be the home folder or the owner's own Claude Code config, "
                         f"or sit inside or hold either: {folder}")
    args = [str(BWRAP), "--unshare-all", "--share-net", "--unshare-user", "--disable-userns", "--cap-drop", "ALL",
            "--die-with-parent", "--new-session", "--clearenv", "--proc", "/proc", "--dev", "/dev", *_system()]
    for place in NET_SYSTEM:
        args += ["--ro-bind-try", place, place]
    # systemd-resolved's stub file is a link into /run, which isn't there: bind what it points to.
    if os.path.exists("/etc/resolv.conf"):
        args += ["--ro-bind", os.path.realpath("/etc/resolv.conf"), "/etc/resolv.conf"]
    args += ["--tmpfs", "/tmp", "--perms", "0700", "--dir", str(home), "--bind", folder, folder]
    if sign_in is not None and os.path.lexists(sign_in):
        source = os.path.abspath(sign_in)
        if os.path.islink(source) or not os.path.isfile(source):
            raise ValueError(f"{source} is not a plain file; the sign-in is bound only where it really is")
        mount_point = os.path.join(folder, CLAUDE_CREDENTIALS)
        if not os.path.lexists(mount_point):  # an empty file to bind over, made here rather than by bwrap
            os.close(os.open(mount_point, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600))
        if os.path.islink(mount_point) or not os.path.isfile(mount_point):
            raise ValueError(f"{mount_point} must be a plain file to bind the sign-in over")
        args += ["--bind", source, mount_point]
    args += ["--bind", os.path.realpath(root), root]
    dot_git = os.path.join(root, ".git")
    if os.path.islink(dot_git):
        raise ValueError(f"{dot_git} is a link; Claude Code will not run there")
    if os.path.lexists(dot_git):
        args += ["--ro-bind", os.path.realpath(dot_git), dot_git]
    args += ["--ro-bind", str(executable), str(executable), "--remount-ro", "/"]
    # XDG_RUNTIME_DIR: its sockets aren't there (Claude Code falls back to TMPDIR). CLAUDE_CONFIG_DIR: always this run's.
    variables = {key: value for key, value in env.items() if key not in ("XDG_RUNTIME_DIR", "CLAUDE_CONFIG_DIR")}
    variables.update({"HOME": str(home), "TMPDIR": "/tmp", "CLAUDE_CONFIG_DIR": folder})
    for key, value in variables.items():
        args += ["--setenv", key, value]
    return args + ["--chdir", root, "--", str(executable), *argv[1:]]


# ---- the Project Lab's script runs: the project's analysis on its real data (DECISIONS 158) -------------------
#
# The owner (2026-10-09): the Lab's tasks may run the project's scripts on its real data, in this sandbox, with the
# internet, as their own Claude Code does. Not inside Claude Code's sandbox above: that one holds the owner's Claude
# Code sign-in, and code a task wrote must never read or write it. The Agora server runs each script the task names in a sandbox of its own:
# - The task's worktree read-only, so a script can't change the code under review, CLAUDE.md, .gitignore or .git.
# - The worktree's outputs/ (a copy of the project's, gitignored) writable: results that name people stay there.
# - The project's own data/ (raw and processed, gitignored, the owner's checkout) read-only, at the worktree's data/,
#   so scripts find it where they look (relative to their own folder). Never writable: no write to data/raw.
# - The project's .venv read-only at the worktree's .venv, and the interpreter it points to; the venv's python is the
#   only program (no shell, no git, no gh, no ssh).
# - The network shared (a script may fetch public data), with the resolver files and certificates read-only.
# - A home folder that is an empty folder in memory: no ~/.ssh, ~/.gitconfig, ~/.config/gh, ~/.claude or anything
#   else of the owner's; no $XDG_RUNTIME_DIR (no SSH agent, keyring or D-Bus), /run or other disks; a private /tmp.
# - --clearenv, then only HOME, TMPDIR, PATH (the venv's bin), LANG and Python's own switches: no tokens, no
#   SSH_AUTH_SOCK, no GIT_* or credential helper. The same namespaces as Claude Code's (no further user namespaces),
#   capabilities dropped, a new session, dies with the server.
LAB_ENV = ("LANG", "LC_ALL", "LC_CTYPE")


def lab_interpreter(venv: Path) -> tuple[str, str]:
    """(the first path the venv's python leads to outside the venv, the real interpreter). The first is where the
    real file is bound, so the venv's own link resolves inside the sandbox; "" when the venv holds the file itself."""
    venv_path = os.path.abspath(venv)
    path = os.path.join(venv_path, "bin", "python")
    for _ in range(16):
        if not os.path.islink(path):
            break
        path = os.path.normpath(os.path.join(os.path.dirname(path), os.readlink(path)))
        if not _within(path, venv_path):
            break
    real = os.path.realpath(os.path.join(venv_path, "bin", "python"))
    if not os.path.isfile(real):
        raise ValueError(f"{venv}/bin/python is not a program")
    return ("" if _within(path, venv_path) else path), real


def lab_script_command(argv: list[str], *, worktree: Path, data: Path, venv: Path, env: dict,
                       home: Path | None = None) -> list[str]:
    """The bwrap command line that runs one of a Lab task's scripts: argv[0] is the worktree's .venv/bin/python (the
    project's venv bound there read-only), the rest the script and its arguments, relative to the worktree."""
    return project_command(argv, worktree=worktree, data=data, venv=venv, env=env, home=home, data_at="data",
                           results="outputs", network=True)


# ---- a project desk's runs (DECISIONS 176) ---------------------------------------------------------------------
#
# The Lab's sandbox above, for any desk in the project registry (projects.py), under the entry's own settings: where
# its data is bound read-only in the copy (`data_at`, or no data at all), which gitignored folder its runs may write
# (`results`, or none: a check writes nothing), and whether the network is shared (`network`; a desk's checks never
# get it). Everything else is exactly the Lab's: the copy read-only, the project's own venv Python the only program, a
# home folder that is an empty folder in memory, no runtime folder, --clearenv with only the named variables. The Lab's
# own runs are this with data/ at data/, outputs/ writable and the network, the same command line as before.
def project_command(argv: list[str], *, worktree: Path, venv: Path, env: dict, data: Path | None = None,
                    data_at: str = "data", results: str | None = "outputs", network: bool = True,
                    home: Path | None = None, secrets_fd: int | None = None) -> list[str]:
    """The bwrap command line that runs argv in a project's task copy: argv[0] is the copy's .venv/bin/python.
    `secrets_fd`: a pipe holding secret_args() (a desk's API keys, DECISIONS 222), which bwrap reads with --args, so
    the keys are set in the script's environment without ever being on a command line; only with the network."""
    if secrets_fd is not None and not network:
        raise ValueError("A desk's keys go only to a script that has the internet")
    home = Path(os.path.abspath(home or Path.home()))
    homes = {str(home), os.path.realpath(home)}
    root = os.path.abspath(worktree)
    places = {"worktree": root, **({"data": os.path.abspath(data)} if data is not None else {}),
              "venv": os.path.abspath(venv)}
    for what, place in places.items():
        if place == "/" or any(_within(h, place) for h in homes) or any(_within(h, os.path.realpath(place))
                                                                        for h in homes):
            raise ValueError(f"The {what} may not be the home folder or a folder holding it: {place}")
        if os.path.islink(place):
            raise ValueError(f"The {what} is a link; the Lab's scripts run only where it really is: {place}")
    for name, relative in (("data folder", data_at), ("results folder", results)):
        if relative is not None and (not relative or relative.startswith("/") or ".." in relative.split("/")
                                     or any(part.startswith(".git") for part in relative.split("/"))):
            raise ValueError(f"The {name} must be a plain folder inside the copy: {relative!r}")
    python = os.path.join(root, ".venv", "bin", "python")
    if not argv or argv[0] != python:
        raise ValueError(f"A Lab script runs only with the project's own interpreter, {python}")
    data_point = os.path.join(root, data_at.strip("/")) if data is not None else None
    outputs = os.path.join(root, results.strip("/")) if results is not None else None
    for mount_point in (data_point, os.path.join(root, ".venv"), outputs):
        if mount_point is not None and (os.path.islink(mount_point) or not os.path.isdir(mount_point)):
            raise ValueError(f"{mount_point} must be a real folder in the worktree")
    hop, real = lab_interpreter(Path(places["venv"]))
    args = [str(BWRAP), "--unshare-all", *(["--share-net"] if network else []), "--unshare-user", "--disable-userns",
            "--cap-drop", "ALL", "--die-with-parent", "--new-session", "--clearenv", "--proc", "/proc", "--dev", "/dev",
            *_system()]
    if network:
        for place in NET_SYSTEM:
            args += ["--ro-bind-try", place, place]
        if os.path.exists("/etc/resolv.conf"):
            args += ["--ro-bind", os.path.realpath("/etc/resolv.conf"), "/etc/resolv.conf"]
    args += ["--tmpfs", "/tmp", "--perms", "0700", "--dir", str(home)]
    # The interpreter: on a system Python only the file (its library is in /usr/lib, bound above); elsewhere (one uv
    # installed, say) its whole folder, read-only, never the home folder or one holding it.
    if not real.startswith("/usr/"):
        prefix = os.path.dirname(os.path.dirname(real))
        if prefix == "/" or any(_within(h, prefix) for h in homes):
            raise ValueError(f"The venv's interpreter lives in {prefix}, which the sandbox will not open")
        args += ["--ro-bind", prefix, prefix]
    if hop:
        args += ["--ro-bind", real, hop]
    args += ["--ro-bind", os.path.realpath(root), root]
    if data_point is not None:
        args += ["--ro-bind", os.path.realpath(places["data"]), data_point]
    args += ["--ro-bind", os.path.realpath(places["venv"]), os.path.join(root, ".venv")]
    if outputs is not None:
        args += ["--bind", os.path.realpath(outputs), outputs]
    args += ["--remount-ro", "/"]
    variables = {key: env[key] for key in LAB_ENV if key in env}
    variables.update({"HOME": str(home), "TMPDIR": "/tmp", "PATH": os.path.join(root, ".venv", "bin"),
                      "PYTHONDONTWRITEBYTECODE": "1", "PYTHONUNBUFFERED": "1"})
    for key, value in variables.items():
        args += ["--setenv", key, value]
    if secrets_fd is not None:
        args += ["--args", str(int(secrets_fd))]
    return args + ["--chdir", root, "--", python, *argv[1:]]


# A desk's API keys (DECISIONS 222, desk_keys.py) as bwrap reads them from a pipe (--args): NUL-separated --setenv
# NAME VALUE triples, after --clearenv and the fixed variables. Only names shaped like a key (never PATH, HOME, LANG,
# PYTHON*, LD_* or anything else the sandbox sets) and printable values without spaces, so nothing else can ride in.
SECRET_NAME = re.compile(r"^[A-Z][A-Z0-9_]{0,58}_(?:KEY|TOKEN)$")
SECRET_VALUE = re.compile(r"[\x21-\x7e]{8,1024}")


def secret_args(keys: dict[str, str]) -> bytes:
    out = b""
    for name, value in keys.items():
        if not SECRET_NAME.match(name) or not SECRET_VALUE.fullmatch(value):
            raise ValueError(f"{name} isn't a key bubblewrap may set")
        out += b"\0".join((b"--setenv", name.encode(), value.encode())) + b"\0"
    return out


# ---- a project desk's Node runs (DECISIONS 205) -----------------------------------------------------------------
#
# Some tasks need Node (Python is the default, not the only option). Two sandboxes, each the desk sandbox above in every other way (new namespaces, --clearenv, no further
# user namespaces, capabilities dropped, a new session, dies with the server, a home folder that is an empty folder in
# memory, no runtime folder, no shared /tmp, nothing of the owner's):
#
# node_command, a check, a preview build or (later) a script: Node is the only program bound (its own install folder,
# read-only, never the home folder or one holding it), no network ever, the copy seen through an overlay whose writes
# land in memory and vanish with the run (so `npm run build` can write dist/ and a test its temp files, and nothing it
# writes reaches the change under review; bwrap's --tmp-overlay), the project's installed packages read-only at its
# node_modules, and at most one folder bound writable over the overlay (a preview build's output, kept in Agora's
# records). No shell: npm scripts are never run through npm or sh; node_tools.script_argv turns one into a plain argument
# list for Node (node itself, or a program of the project's own packages that is JavaScript).
#
# npm_command, the install: npm (Node running npm's own npm-cli.js, from the same install) with the network, writing
# only a staging folder holding copies of the project's package.json and package-lock.json (nothing else of the project
# is there: no code, no data, no .npmrc) and npm's download cache, both Agora's own. Install scripts are off
# (npm_config_ignore_scripts), the owner's npm settings are not read (empty user and global config files), so the only
# code that runs with the network is npm's own; the packages it unpacks run later only in node_command's offline sandbox.
NODE_ENV = ("LANG", "LC_ALL", "LC_CTYPE")
SCRIPT_ENV = re.compile(r"^[A-Z][A-Z0-9_]{0,40}$")
SCRIPT_ENV_DENIED = frozenset({"PATH", "HOME", "TMPDIR", "NODE_OPTIONS", "NODE_PATH", "NODE_EXTRA_CA_CERTS"})
NPM_CLI = ("lib", "node_modules", "npm", "bin", "npm-cli.js")


def node_runtime(environ=None) -> tuple[str, str]:
    """(Node's real executable, the folder it is installed in): AGORA_NODE, else the `node` on the server's PATH, else
    the newest one mise installed, else /usr/bin/node. A link that leads to something not named node (a version
    manager's shim) is not Node. ValueError when there is none."""
    environ = os.environ if environ is None else environ
    candidates = [environ.get("AGORA_NODE", ""), shutil.which("node", path=environ.get("PATH")) or ""]
    installs = Path.home() / ".local" / "share" / "mise" / "installs" / "node"
    if installs.is_dir():
        versions = sorted((p for p in installs.iterdir() if p.name[:1].isdigit()),
                          key=lambda p: [int(x) if x.isdigit() else 0 for x in p.name.split(".")], reverse=True)
        candidates += [str(p / "bin" / "node") for p in versions]
    candidates += ["/usr/bin/node", "/usr/local/bin/node"]
    for candidate in filter(None, candidates):
        real = os.path.realpath(candidate)
        if os.path.basename(real) in ("node", "nodejs") and os.path.isfile(real) and os.access(real, os.X_OK):
            return real, os.path.dirname(os.path.dirname(real))
    raise ValueError("Node isn't installed on this computer (or AGORA_NODE doesn't name it)")


def npm_cli(prefix: str) -> str:
    path = os.path.join(prefix, *NPM_CLI)
    if not os.path.isfile(path):
        raise ValueError(f"npm isn't installed with Node in {prefix}")
    return path


def _node_base(real: str, prefix: str, homes: set[str], home: Path, network: bool) -> list[str]:
    """What both Node sandboxes start with: the namespaces, the system's libraries, the resolver files only with the
    network, a private /tmp, an empty home folder and Node's own install folder read-only."""
    if prefix in ("/", "") or any(_within(h, prefix) for h in homes):
        raise ValueError(f"Node lives in {prefix}, which the sandbox will not open")
    args = [str(BWRAP), "--unshare-all", *(["--share-net"] if network else []), "--unshare-user", "--disable-userns",
            "--cap-drop", "ALL", "--die-with-parent", "--new-session", "--clearenv", "--proc", "/proc", "--dev", "/dev",
            *_system()]
    if network:
        for place in NET_SYSTEM:
            args += ["--ro-bind-try", place, place]
        if os.path.exists("/etc/resolv.conf"):
            args += ["--ro-bind", os.path.realpath("/etc/resolv.conf"), "/etc/resolv.conf"]
    args += ["--tmpfs", "/tmp", "--perms", "0700", "--dir", str(home)]
    # A system Node: the one file (its libraries and npm are in /usr/lib, bound above); elsewhere (mise, say) its whole
    # install folder, read-only.
    args += ["--ro-bind", real, real] if prefix in ("/usr", "/usr/local") else ["--ro-bind", prefix, prefix]
    return args


def _plain_folder(what: str, place: str, homes: set[str]) -> str:
    place = os.path.abspath(place)
    if place == "/" or any(_within(h, place) or _within(h, os.path.realpath(place)) for h in homes):
        raise ValueError(f"The {what} may not be the home folder or a folder holding it: {place}")
    if os.path.islink(place) or not os.path.isdir(place):
        raise ValueError(f"The {what} must be a real folder: {place}")
    return place


def node_command(argv: list[str], *, worktree: Path, package: Path, env: dict, modules: Path | None = None,
                 output: tuple[Path, Path] | None = None, script_env: dict | None = None,
                 home: Path | None = None) -> list[str]:
    """The bwrap command line that runs argv (argv[0] is Node's real executable, node_runtime()) in a project's copy,
    from `package` (the copy's folder holding package.json): the copy through an overlay whose writes vanish, `modules`
    (the installed packages' node_modules, Agora's) read-only at package/node_modules, `output` (where the run sees it
    in the copy, the real folder) the one writable place. Never the network."""
    home = Path(os.path.abspath(home or Path.home()))
    homes = {str(home), os.path.realpath(home)}
    real, prefix = node_runtime()
    if not argv or os.path.realpath(argv[0]) != real:
        raise ValueError(f"A project's Node run uses only Node itself, {real}")
    root = _plain_folder("copy", str(worktree), homes)
    folder = os.path.abspath(package)
    if not _within(folder, root) or ".git" in os.path.relpath(folder, root).split(os.sep):
        raise ValueError(f"The package folder must be inside the copy: {folder}")
    args = _node_base(real, prefix, homes, home, network=False)
    args += ["--overlay-src", os.path.realpath(root), "--tmp-overlay", root]
    # The owner's checkout (a preview's build) holds git's own folder: hidden, as an empty folder in memory.
    if os.path.isdir(os.path.join(root, ".git")) and not os.path.islink(os.path.join(root, ".git")):
        args += ["--tmpfs", os.path.join(root, ".git")]
    # Its packages are only what Agora installed: never a node_modules already in the folder (the owner's own install).
    if modules is not None:
        args += ["--ro-bind", _plain_folder("packages folder", str(modules), homes), os.path.join(folder, "node_modules")]
    else:
        args += ["--tmpfs", os.path.join(folder, "node_modules")]
    if output is not None:
        seen, source = os.path.abspath(output[0]), _plain_folder("output folder", str(output[1]), homes)
        relative = os.path.relpath(seen, root)
        if not _within(seen, root) or seen == root or any(part.startswith(".git") or part == ".."
                                                           for part in relative.split(os.sep)):
            raise ValueError(f"The output folder must be a plain folder inside the copy: {seen}")
        args += ["--bind", source, seen]
    args += ["--remount-ro", "/"]
    variables = {key: env[key] for key in NODE_ENV if key in env}
    for key, value in (script_env or {}).items():  # an npm script's own NAME=value words (node_tools.script_argv)
        if not SCRIPT_ENV.match(key) or key in SCRIPT_ENV_DENIED or key.startswith(("LD_", "npm_")):
            raise ValueError(f"An npm script may not set {key}")
        variables[key] = value
    variables.update({"HOME": str(home), "TMPDIR": "/tmp", "CI": "1", "NO_COLOR": "1", "NO_UPDATE_NOTIFIER": "1",
                      "PATH": os.path.join(folder, "node_modules", ".bin") + ":" + os.path.dirname(real)})
    for key, value in variables.items():
        args += ["--setenv", key, value]
    return args + ["--chdir", folder, "--", real, *argv[1:]]


def npm_command(words: list[str], *, staging: Path, cache: Path, config: Path, home: Path | None = None) -> list[str]:
    """The bwrap command line that runs npm (`words`: its arguments, `ci` or `install --package-lock-only`) in
    `staging` (Agora's folder holding copies of package.json and package-lock.json) with the network, npm's cache in
    `cache` and its user and global settings the two empty files in `config`; install scripts off."""
    home = Path(os.path.abspath(home or Path.home()))
    homes = {str(home), os.path.realpath(home)}
    real, prefix = node_runtime()
    cli = npm_cli(prefix)
    if not words or words[0] not in ("ci", "install"):
        raise ValueError("npm runs here only to install the project's packages")
    if words[0] == "install" and "--package-lock-only" not in words:
        raise ValueError("npm install runs here only to write package-lock.json (--package-lock-only)")
    places = [_plain_folder(what, str(place), homes) for what, place in
              (("staging folder", staging), ("npm cache", cache), ("npm settings folder", config))]
    args = _node_base(real, prefix, homes, home, network=True)
    for place in places[:2]:
        args += ["--bind", os.path.realpath(place), place]
    args += ["--ro-bind", os.path.realpath(places[2]), places[2], "--remount-ro", "/"]
    user, system = os.path.join(places[2], "user-npmrc"), os.path.join(places[2], "global-npmrc")
    variables = {"HOME": str(home), "TMPDIR": "/tmp", "PATH": os.path.dirname(real), "NO_COLOR": "1",
                 "npm_config_cache": places[1], "npm_config_userconfig": user, "npm_config_globalconfig": system,
                 "npm_config_ignore_scripts": "true", "npm_config_audit": "false", "npm_config_fund": "false",
                 "npm_config_update_notifier": "false", "npm_config_registry": "https://registry.npmjs.org/"}
    for key, value in variables.items():
        args += ["--setenv", key, value]
    return args + ["--chdir", places[0], "--", real, cli, *words, "--ignore-scripts", "--no-audit", "--no-fund"]


# ---- .git made inside ------------------------------------------------------------------------------

def git_entries(folders: list[Path]) -> set[str]:
    """Every path segment named .git under the folders, without following links."""
    found: set[str] = set()
    for folder in folders:
        for top, dirs, files in os.walk(folder):
            for name in (*dirs, *files):
                if name == ".git":
                    found.add(os.path.join(top, name))
    return found


def remove_new_git(folders: list[Path], before: set[str]) -> list[str]:
    made = sorted(git_entries(folders) - before)
    for path in made:
        if os.path.isdir(path) and not os.path.islink(path):
            shutil.rmtree(path, ignore_errors=True)
        else:
            try:
                os.unlink(path)
            except OSError:
                pass
    return made


# ---- the Wayland gate ------------------------------------------------------------------------------

class GateError(Exception):
    """The client broke the protocol or asked for a hidden global: its connection is closed."""


MAX_FDS = 28  # libwayland's limit per message batch on either side


class _Stream:
    """Splits a byte stream into Wayland messages: object id, then opcode and size in one word."""

    def __init__(self) -> None:
        self.buffer = bytearray()

    def feed(self, data: bytes) -> list[bytes]:
        self.buffer += data
        messages = []
        while len(self.buffer) >= 8:
            _, word = struct.unpack_from("=II", self.buffer, 0)
            size = word >> 16
            if size < 8 or size % 4:
                raise GateError(f"bad message size {size}")
            if len(self.buffer) < size:
                break
            messages.append(bytes(self.buffer[:size]))
            del self.buffer[:size]
        return messages


def _string(message: bytes, offset: int) -> tuple[str, int]:
    if offset + 4 > len(message):
        raise GateError("short message")
    (length,) = struct.unpack_from("=I", message, offset)
    start, end = offset + 4, offset + 4 + length
    if length == 0 or end > len(message) or message[end - 1] != 0:
        raise GateError("bad string")
    return message[start:end - 1].decode("utf-8", "replace"), offset + 4 + ((length + 3) & ~3)


class _Connection:
    def __init__(self, client: socket.socket, server: socket.socket) -> None:
        self.client, self.server = client, server
        self.registries: set[int] = set()
        self.globals: dict[int, str] = {}  # the names the client was shown, and their interfaces
        self.lock = threading.Lock()
        self.closed = False

    def from_client(self, message: bytes) -> bytes:
        obj, word = struct.unpack_from("=II", message, 0)
        opcode = word & 0xFFFF
        with self.lock:
            if obj == 1 and opcode == 1:  # wl_display.get_registry(new_id)
                if len(message) < 12:
                    raise GateError("short get_registry")
                self.registries.add(struct.unpack_from("=I", message, 8)[0])
            elif obj in self.registries:
                if opcode != 0 or len(message) < 12:  # wl_registry has one request: bind
                    raise GateError("unknown registry request")
                name = struct.unpack_from("=I", message, 8)[0]
                interface, _ = _string(message, 12)
                if self.globals.get(name) != interface or interface not in WAYLAND_GLOBALS:
                    raise GateError(f"bind of a hidden global ({interface})")
        return message

    def from_server(self, message: bytes) -> bytes:
        obj, word = struct.unpack_from("=II", message, 0)
        opcode = word & 0xFFFF
        with self.lock:
            if obj == 1 and opcode == 1 and len(message) >= 12:  # wl_display.delete_id
                self.registries.discard(struct.unpack_from("=I", message, 8)[0])
            elif obj in self.registries:
                if len(message) < 12:
                    raise GateError("short registry event")
                name = struct.unpack_from("=I", message, 8)[0]
                if opcode == 0:  # global(name, interface, version)
                    interface, _ = _string(message, 12)
                    if interface not in WAYLAND_GLOBALS:
                        return b""
                    self.globals[name] = interface
                elif opcode == 1:  # global_remove(name)
                    if name not in self.globals:
                        return b""
        return message

    def pump(self, source: socket.socket, target: socket.socket, check) -> None:
        stream = _Stream()
        pending: list[int] = []
        try:
            while True:
                data, fds, flags, _ = socket.recv_fds(source, 65536, 253)
                pending += fds
                if flags & getattr(socket, "MSG_CTRUNC", 0x8):
                    raise GateError("too many file descriptors")
                if not data:
                    break
                out = b"".join(check(message) for message in stream.feed(data))
                if out:
                    self._send(target, out, pending)
                    pending = []
        except (GateError, OSError):
            pass
        finally:
            for fd in pending:
                os.close(fd)
            self.close()

    @staticmethod
    def _send(target: socket.socket, data: bytes, fds: list[int]) -> None:
        try:
            view, left = memoryview(data), list(fds)
            while left:  # at most MAX_FDS with each send, all of them before or with the bytes that use them
                batch, left = left[:MAX_FDS], left[MAX_FDS:]
                cut = 4 if left and len(view) > 4 else len(view)
                sent = socket.send_fds(target, [view[:cut]], batch)
                view = view[sent:]
            while view:
                sent = target.send(view)
                view = view[sent:]
        finally:
            for fd in fds:  # the copies this process received
                os.close(fd)

    def close(self) -> None:
        with self.lock:
            if self.closed:
                return
            self.closed = True
        for sock in (self.client, self.server):
            try:
                sock.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            sock.close()


class WaylandGate:
    """A Wayland socket for one sandboxed run, in a private folder, that passes everything to the user's
    compositor except the globals the sandbox may not have (see the module docstring)."""

    def __init__(self, upstream: str) -> None:
        self.upstream = upstream
        runtime = os.environ.get("XDG_RUNTIME_DIR") or None
        self.folder = Path(tempfile.mkdtemp(prefix="agora-gate-", dir=runtime))
        self.path = str(self.folder / WAYLAND_NAME)
        self.listener = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.listener.bind(self.path)
        os.chmod(self.path, 0o600)
        self.listener.listen(8)
        self.listener.settimeout(0.2)
        self.connections: list[_Connection] = []
        self.running = True
        self.thread = threading.Thread(target=self._accept, name="wayland-gate", daemon=True)
        self.thread.start()

    def _accept(self) -> None:
        while self.running:
            try:
                client, _ = self.listener.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            client.settimeout(None)
            server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            try:
                server.connect(self.upstream)
            except OSError:
                client.close()
                server.close()
                continue
            connection = _Connection(client, server)
            self.connections.append(connection)
            for source, target, check in ((client, server, connection.from_client),
                                          (server, client, connection.from_server)):
                threading.Thread(target=connection.pump, args=(source, target, check), daemon=True).start()

    def close(self) -> None:
        self.running = False
        self.thread.join(timeout=2)
        self.listener.close()
        for connection in self.connections:
            connection.close()
        shutil.rmtree(self.folder, ignore_errors=True)
