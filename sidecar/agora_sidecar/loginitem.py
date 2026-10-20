"""The Agora server as a login item: started at login, and again if it stops. On macOS a LaunchAgent (launchd), on
Linux a systemd user service; the same commands install either.

    uv run --project sidecar agora-sidecar --install-login-item     # write the plist and start the server now
    uv run --project sidecar agora-sidecar --uninstall-login-item   # stop the server and remove the plist
    uv run --project sidecar agora-sidecar --status                 # installed? running? from which checkout?
    (--dry-run with either of the first two shows what would change and changes nothing)

The plist (~/Library/LaunchAgents/org.agentagora.server.plist) runs `uv run --project <repo>/sidecar agora-sidecar`
in the checkout it was installed from: at login (RunAtLoad), and again whenever the server exits with an error or to
restart (KeepAlive with SuccessfulExit false), never more often than every ThrottleInterval seconds, so a server that
fails at start can't spin. Its output goes to AGORA_HOME/logs/server.log. It carries a PATH that finds uv, git, claude,
gh and Godot, the Agora home and the AGORA_ settings set when it was installed; never the API key, which the server reads from
the Keychain itself (credentials.py). A server that finds its port taken (one started by hand) exits cleanly, and
launchd leaves it be until it is asked again (the world's Start button asks with `launchctl kickstart`).

AGORA_HOME/login-item.json records what was installed, for the world and the server's status: the world starts the
server through launchd only when that record is in its own Agora home and names its port.

AGORA_LAUNCH_AGENTS replaces ~/Library/LaunchAgents and AGORA_LAUNCHCTL replaces /bin/launchctl, so all of this can
be tried against a scratch folder and a stand-in launchctl, never the real launchd.

On Linux the same commands write a systemd user unit instead (~/.config/systemd/user/agora-sidecar.service) and drive
it with `systemctl --user`: the same command in the same checkout, the same environment (never the key, which the
server reads from the desktop keyring itself), its output appended to the same log, started with the graphical
session (the keyring and the preview windows need it) and again whenever it exits with an error or to restart
(Restart=on-failure), at most once every RESTART_SECONDS. A server that finds its port taken exits 0, which systemd
counts as a success and leaves be. AGORA_SYSTEMD_USER replaces the unit folder and AGORA_SYSTEMCTL replaces
/usr/bin/systemctl, so the tests use a scratch folder and a stand-in, never the user's real systemd.
"""
from __future__ import annotations

import json
import os
import plistlib
import shlex
import shutil
import socket
import subprocess
import sys
import time
from pathlib import Path
from typing import Callable

from .store import REPO_ROOT, agora_home, write_json

LABEL = "org.agentagora.server"
THROTTLE_SECONDS = 15
DEFAULT_PORT = 8765
RECORD = "login-item.json"
# Settings carried into the login item when they are set at install time (docs/SETUP.md lists them). Test-only knobs
# (AGORA_FAKE, AGORA_RUN_SPEED) and the API key never are.
SETTINGS = ("AGORA_PORT", "AGORA_MODEL", "AGORA_EFFORT", "AGORA_TASK_EFFORT", "AGORA_TASK_BUDGET_USD",
            "AGORA_TASK_BUDGET_MAX", "AGORA_REPO", "AGORA_GODOT", "AGORA_CHECKS",
            "AGORA_CONFIRM_KEY", "AGORA_PUBLISH_ON_ITS_OWN")  # the confirm key's name; publishing on its own (272)
STANDARD_PATH = ("/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin")
UV_PLACES = ("~/.local/bin/uv", "~/.cargo/bin/uv", "/opt/homebrew/bin/uv", "/usr/local/bin/uv")
INSTALL = "uv run --project sidecar agora-sidecar --install-login-item"
UNIT = "agora-sidecar.service"
# systemd waits this long before starting a server that stopped with an error or to restart, and keeps trying (as
# launchd does), so a server that fails at start can't spin.
RESTART_SECONDS = 5

Run = Callable[[list[str]], subprocess.CompletedProcess]
Out = Callable[[str], None]


def launch_agents() -> Path:
    return Path(os.environ.get("AGORA_LAUNCH_AGENTS") or Path.home() / "Library" / "LaunchAgents")


def launchctl() -> str:
    return os.environ.get("AGORA_LAUNCHCTL") or "/bin/launchctl"


def domain() -> str:
    return f"gui/{os.getuid()}"


def service() -> str:
    return f"{domain()}/{LABEL}"


def system() -> str:
    """Which service manager runs the login item here: launchd on macOS, systemd elsewhere."""
    return "launchd" if sys.platform == "darwin" else "systemd"


def plist_path(agents: Path | None = None) -> Path:
    return (agents or launch_agents()) / f"{LABEL}.plist"


def record_path(home: Path | None = None) -> Path:
    return (home or agora_home()) / RECORD


def _run(argv: list[str]) -> subprocess.CompletedProcess:
    return subprocess.run(argv, capture_output=True, text=True, timeout=30, stdin=subprocess.DEVNULL, check=False)


def _now() -> str:
    return time.strftime("%Y-%m-%dT%H:%M:%S%z")


def find_uv(environ=os.environ) -> str | None:
    """The uv running this command (uv tells what it runs where it is), else the one on PATH, else the usual places."""
    candidates = [environ.get("UV", ""), shutil.which("uv", path=environ.get("PATH")) or ""]
    candidates += [os.path.expanduser(place) for place in UV_PLACES]
    for candidate in candidates:
        if candidate and os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return os.path.abspath(candidate)
    return None


def service_path(*tools: str | None) -> str:
    """PATH for the login item: the folders of the tools as found now (uv, git, gh, claude, and Godot, which the sandboxed
    checks find on the PATH on Linux: without it they never ran) that aren't usual places, then the usual places in
    their usual order."""
    folders = [os.path.dirname(os.path.abspath(tool)) for tool in tools if tool]
    return ":".join(dict.fromkeys([*(folder for folder in folders if folder not in STANDARD_PATH), *STANDARD_PATH]))


def settings_from(environ) -> dict[str, str]:
    return {name: environ[name] for name in SETTINGS if environ.get(name)}


def plist_for(*, repo: Path, uv: str, home: Path, path: str, settings: dict[str, str]) -> dict:
    log = str(home / "logs" / "server.log")
    environment = {"PATH": path, "AGORA_HOME": str(home), "AGORA_STARTED_BY": "login-item", "PYTHONUNBUFFERED": "1",
                   **settings}
    return {
        "Label": LABEL,
        "ProgramArguments": [uv, "run", "--project", str(repo / "sidecar"), "agora-sidecar"],
        "WorkingDirectory": str(repo),
        "EnvironmentVariables": environment,
        "RunAtLoad": True,
        # Again whenever it exits with an error or to restart (lifecycle.RESTART_EXIT); not after a clean exit,
        # which is how a server that finds its port taken steps aside.
        "KeepAlive": {"SuccessfulExit": False},
        # Never more than one start per this many seconds, so a server that fails at start can't spin.
        "ThrottleInterval": THROTTLE_SECONDS,
        # Only in the user's own graphical session: the Keychain and the sandboxed preview windows need it.
        "LimitLoadToSessionType": "Aqua",
        "StandardOutPath": log,
        "StandardErrorPath": log,
    }


def answering(port: int) -> bool:
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=0.5):
            return True
    except OSError:
        return False


def summary(home: Path | None = None) -> dict:
    """Whether a login item is installed for this Agora home: its record is here and its plist (or unit) exists."""
    try:
        record = json.loads(record_path(home).read_text(encoding="utf-8"))
        if record.get("kind") == "systemd":
            installed_file = Path(record["unit"])
            found = {"kind": "systemd", "label": UNIT, "unit": str(installed_file)}
        else:
            installed_file = Path(record["plist"])
            found = {"kind": "launchd", "label": LABEL, "plist": str(installed_file)}
        installed = installed_file.is_file()
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        return {"installed": False, "label": UNIT if system() == "systemd" else LABEL, "kind": system()}
    return {"installed": installed, **found, "repo": str(record.get("repo", "")),
            "port": record.get("port", DEFAULT_PORT)}


def _shown(path: Path | str) -> str:
    text = str(path)
    home = str(Path.home())
    return "~" + text[len(home):] if text.startswith(home + os.sep) else text


# ---- install, uninstall, status ------------------------------------------------------------------------------------

def install(*, kind: str | None = None, **options) -> int:
    """Install the login item for this machine's service manager (`kind` "launchd" or "systemd" picks one)."""
    return (install_systemd if (kind or system()) == "systemd" else install_launchd)(**options)


def uninstall(*, kind: str | None = None, **options) -> int:
    return (uninstall_systemd if (kind or system()) == "systemd" else uninstall_launchd)(**options)


def status(*, kind: str | None = None, **options) -> int:
    return (status_systemd if (kind or system()) == "systemd" else status_launchd)(**options)


def install_launchd(*, dry_run: bool = False, run: Run = _run, agents: Path | None = None, home: Path | None = None,
                    repo: Path = REPO_ROOT, environ=os.environ, out: Out = print, pause: float = 0.5) -> int:
    uv = find_uv(environ)
    if uv is None:
        out("Couldn't find uv, which runs the Hyprtown server. Install it (https://docs.astral.sh/uv/), then run this again.")
        return 1
    home = Path(home or agora_home()).resolve()
    settings = settings_from(environ)
    port = int(settings.get("AGORA_PORT", DEFAULT_PORT))
    searched = environ.get("PATH")
    path = service_path(uv, shutil.which("git", path=searched), shutil.which("gh", path=searched),
                        shutil.which("claude", path=searched),
                        shutil.which("godot", path=searched))
    data = plist_for(repo=repo, uv=uv, home=home, path=path, settings=settings)
    target = plist_path(agents)
    bootout = [launchctl(), "bootout", service()]
    enable = [launchctl(), "enable", service()]
    bootstrap = [launchctl(), "bootstrap", domain(), str(target)]
    if dry_run:
        out(f"Would write {target}:\n")
        out(plistlib.dumps(data).decode())
        out(f"Would write {record_path(home)}, then run:")
        for argv in (bootout, enable, bootstrap):
            out("  " + shlex.join(argv))
        return 0
    (home / "logs").mkdir(parents=True, exist_ok=True)
    target.parent.mkdir(parents=True, exist_ok=True)
    temp = target.with_name(target.name + ".tmp")
    temp.write_bytes(plistlib.dumps(data))
    os.replace(temp, target)
    write_json(record_path(home), {"label": LABEL, "plist": str(target), "domain": domain(), "repo": str(repo),
                                   "uv": uv, "port": port, "home": str(home), "installed_at": _now()})
    reinstall = run(bootout).returncode == 0  # a login item already loaded: its server stops here
    if reinstall:
        time.sleep(pause)
    held = answering(port)
    run(enable)
    result = run(bootstrap)
    for _ in range(5):  # launchd can take a moment to let go of the one just booted out
        if result.returncode == 0:
            break
        time.sleep(pause)
        result = run(bootstrap)
    if result.returncode != 0:
        said = (result.stderr or result.stdout or "").strip()
        out(f"Wrote {_shown(target)}, but launchctl couldn't load it: {said or f'exit {result.returncode}'}")
        return 1
    out("Installed the Hyprtown server as a login item: it starts now, at every login, and again if it stops.")
    out(f"  plist     {_shown(target)}")
    out(f"  runs      {shlex.join(data['ProgramArguments'])}")
    out(f"  in        {repo}")
    out(f"  home      {_shown(home)}   port {port}")
    out(f"  log       {_shown(home / 'logs' / 'server.log')}")
    if settings:
        out(f"  settings  {' '.join(f'{name}={value}' for name, value in settings.items())}  (from this shell)")
    out("  API key   the server reads the Keychain item anthropic-api-key itself; nothing secret is in the plist")
    if reinstall:
        out("It was already installed: the login item's server restarted with these settings.")
    if held:
        out(f"Another server (one you started by hand?) is answering on port {port}, so the login item's server "
            "stepped aside. Stop that one once nothing is running (Ctrl-C in its terminal), then press Start in the "
            f"world, or run: launchctl kickstart {service()}")
    out("Check on it with: uv run --project sidecar agora-sidecar --status")
    return 0


def uninstall_launchd(*, dry_run: bool = False, run: Run = _run, agents: Path | None = None,
                      home: Path | None = None, out: Out = print) -> int:
    target = plist_path(agents)
    records = {record_path(home)}
    try:
        installed_home = plistlib.loads(target.read_bytes()).get("EnvironmentVariables", {}).get("AGORA_HOME")
        if installed_home:
            records.add(Path(installed_home) / RECORD)
    except (OSError, ValueError, plistlib.InvalidFileException, AttributeError):
        pass
    bootout = [launchctl(), "bootout", service()]
    if dry_run:
        out(f"Would run:\n  {shlex.join(bootout)}")
        out("Would remove " + ", ".join(str(path) for path in [target, *sorted(records)]))
        return 0
    stopped = run(bootout).returncode == 0
    existed = target.exists()
    target.unlink(missing_ok=True)
    for record in records:
        record.unlink(missing_ok=True)
    if stopped:
        out("Stopped the login item's Hyprtown server and removed the login item. Start the server from the world, or "
            "in a terminal: uv run --project sidecar agora-sidecar")
    elif existed:
        out("Removed the login item (it wasn't loaded).")
    else:
        out("There was no login item to remove.")
    return 0


def launchd_state(run: Run = _run) -> dict:
    """What launchd says about the login item: loaded or not, and its state, pid and last exit code."""
    result = run([launchctl(), "print", service()])
    if result.returncode != 0:
        return {"loaded": False}
    state: dict = {"loaded": True}
    for line in (result.stdout or "").splitlines():
        if not line.startswith("\t") or line.startswith("\t\t"):
            continue  # only the service's own lines, not its nested sections
        key, sep, value = line.strip().partition(" = ")
        if sep and key in ("state", "pid", "last exit code", "runs"):
            state.setdefault(key, value.strip())
    return state


def status_launchd(*, run: Run = _run, agents: Path | None = None, home: Path | None = None, environ=os.environ,
                   out: Out = print) -> int:
    target = plist_path(agents)
    port = int(environ.get("AGORA_PORT") or DEFAULT_PORT)
    home = Path(home or agora_home())
    if target.exists():
        try:
            data = plistlib.loads(target.read_bytes())
        except (OSError, ValueError, plistlib.InvalidFileException):
            data = {}
        env = data.get("EnvironmentVariables", {}) if isinstance(data, dict) else {}
        port = int(env.get("AGORA_PORT", DEFAULT_PORT))
        home = Path(env.get("AGORA_HOME") or home)
        out(f"Login item: installed ({_shown(target)})")
        out(f"  runs     {shlex.join(data.get('ProgramArguments', []))}")
        out(f"  in       {data.get('WorkingDirectory', '?')}")
        out(f"  home     {_shown(home)}   port {port}")
        state = launchd_state(run)
        if not state["loaded"]:
            out("  launchd  not loaded: it won't start at login. (System Settings › General › Login Items can turn it "
                f"off.) Load it again with: {INSTALL}")
        elif state.get("state") == "running":
            out(f"  launchd  running, pid {state.get('pid', '?')}")
        else:
            out(f"  launchd  loaded, not running (last exit code {state.get('last exit code', '?')}); the world's Start "
                f"button starts it, or: launchctl kickstart {service()}")
    else:
        out(f"Login item: not installed. To start the server at login and keep it running: {INSTALL}")
    return server_status(port, home, out)


def server_status(port: int, home: Path, out: Out) -> int:
    """The second half of --status, the same on both systems: which server answers, and where the log is."""
    record: dict = {}
    try:
        record = json.loads((home / "server.json").read_text(encoding="utf-8"))
        os.kill(int(record["pid"]), 0)
    except (OSError, ValueError, KeyError, TypeError):
        record = {}
    if answering(port) and record:
        how = {"login-item": "by the login item", "world": "by the world"}.get(record.get("started_by"), "by hand")
        out(f"Server: running on port {port}, pid {record['pid']}, since {record.get('started_at', '?')}, started {how}, "
            f"from {record.get('repo', '?')} at {record.get('commit') or 'an unknown commit'}")
    elif answering(port):
        out(f"Server: something answers on port {port}, but it left no record in {_shown(home)}")
    else:
        out(f"Server: not running on port {port}")
    out(f"Log: {_shown(home / 'logs' / 'server.log')}")
    return 0


# ---- Linux: a systemd user service ---------------------------------------------------------------------------------

def systemd_user_dir() -> Path:
    configured = os.environ.get("AGORA_SYSTEMD_USER")
    if configured:
        return Path(configured)
    config = os.environ.get("XDG_CONFIG_HOME") or str(Path.home() / ".config")
    return Path(config) / "systemd" / "user"


def systemctl() -> str:
    return os.environ.get("AGORA_SYSTEMCTL") or "/usr/bin/systemctl"


def unit_path(units: Path | None = None) -> Path:
    return (units or systemd_user_dir()) / UNIT


def _unit_value(text: str, *, exec_line: bool = False) -> str:
    """One value quoted for a unit file: in double quotes, with backslashes, quotes and % (a specifier) escaped, and $
    too on an Exec line (where it would expand a variable)."""
    if "\n" in text:
        raise ValueError("a unit file value can't hold a line break")
    text = text.replace("\\", "\\\\").replace('"', '\\"').replace("%", "%%")
    if exec_line:
        text = text.replace("$", "$$")
    return f'"{text}"'


def _unit_path_value(path: Path | str) -> str:
    """A path setting (WorkingDirectory=, StandardOutput=append:): unquoted, with % escaped."""
    text = str(path)
    if "\n" in text:
        raise ValueError("a unit file path can't hold a line break")
    return text.replace("%", "%%")


def _unit_unquote(value: str) -> str:
    """The value _unit_value() quoted (without its $ escaping)."""
    if len(value) >= 2 and value[0] == value[-1] == '"':
        value = value[1:-1]
    out, escaped = [], False
    for char in value:
        if escaped:
            out.append(char)
            escaped = False
        elif char == "\\":
            escaped = True
        else:
            out.append(char)
    return "".join(out).replace("%%", "%")


def unit_for(*, repo: Path, uv: str, home: Path, path: str, settings: dict[str, str]) -> str:
    """The unit file: the same command, folder, environment and log as the LaunchAgent's plist."""
    log = home / "logs" / "server.log"
    environment = {"PATH": path, "AGORA_HOME": str(home), "AGORA_STARTED_BY": "login-item", "PYTHONUNBUFFERED": "1",
                   **settings}
    argv = [uv, "run", "--project", str(repo / "sidecar"), "agora-sidecar"]
    lines = [
        "# Written by `agora-sidecar --install-login-item` and removed by --uninstall-login-item. It holds no secret:",
        "# the server reads the API key from the desktop keyring itself.",
        "[Unit]",
        "Description=Hyprtown server",
        # With the user's graphical session, as the LaunchAgent is limited to the Aqua session: the keyring and the
        # sandboxed preview windows need it. It stops when the session ends.
        "After=graphical-session.target",
        "PartOf=graphical-session.target",
        # Never give up restarting it (launchd doesn't): RestartSec keeps a server that fails at start from spinning.
        "StartLimitIntervalSec=0",
        "",
        "[Service]",
        "Type=simple",
        f"WorkingDirectory={_unit_path_value(repo)}",
        *(f"Environment={_unit_value(f'{name}={value}')}" for name, value in environment.items()),
        "ExecStart=" + " ".join(_unit_value(arg, exec_line=True) for arg in argv),
        # Again whenever it exits with an error or to restart (lifecycle.RESTART_EXIT is not 0); not after a clean
        # exit, which is how a server that finds its port taken steps aside.
        "Restart=on-failure",
        f"RestartSec={RESTART_SECONDS}",
        f"StandardOutput=append:{_unit_path_value(log)}",
        f"StandardError=append:{_unit_path_value(log)}",
        "",
        "[Install]",
        "WantedBy=graphical-session.target",
        "",
    ]
    return "\n".join(lines)


def read_unit(target: Path) -> dict:
    """What an installed unit runs: its environment, command line and folder, as written by unit_for()."""
    env: dict[str, str] = {}
    found = {"env": env, "exec": "", "dir": ""}
    for line in target.read_text(encoding="utf-8").splitlines():
        key, _, value = line.partition("=")
        if key == "Environment":
            name, _, setting = _unit_unquote(value).partition("=")
            env[name] = setting
        elif key == "ExecStart":
            found["exec"] = value.replace("$$", "$").replace("%%", "%")
        elif key == "WorkingDirectory":
            found["dir"] = value.replace("%%", "%")
    return found


def _said(result: subprocess.CompletedProcess) -> str:
    return (result.stderr or result.stdout or "").strip() or f"exit {result.returncode}"


def install_systemd(*, dry_run: bool = False, run: Run = _run, units: Path | None = None, home: Path | None = None,
                    repo: Path = REPO_ROOT, environ=os.environ, out: Out = print, pause: float = 0.5) -> int:
    searched = environ.get("PATH")
    # The uv on PATH first: version managers (mise, asdf) put a link there that survives an upgrade, while the uv
    # running this command (UV) is the versioned binary, which an upgrade removes.
    on_path = shutil.which("uv", path=searched)
    uv = os.path.abspath(on_path) if on_path else find_uv(environ)
    if uv is None:
        out("Couldn't find uv, which runs the Hyprtown server. Install it (https://docs.astral.sh/uv/), then run this again.")
        return 1
    home = Path(home or agora_home()).resolve()
    settings = settings_from(environ)
    port = int(settings.get("AGORA_PORT", DEFAULT_PORT))
    path = service_path(uv, shutil.which("git", path=searched), shutil.which("gh", path=searched),
                        shutil.which("claude", path=searched),
                        shutil.which("godot", path=searched))
    try:
        text = unit_for(repo=repo, uv=uv, home=home, path=path, settings=settings)
    except ValueError as error:
        out(f"Couldn't write the service: {error}.")
        return 1
    target = unit_path(units)
    tool = systemctl()
    active = [tool, "--user", "is-active", "--quiet", UNIT]
    reload = [tool, "--user", "daemon-reload"]
    enable = [tool, "--user", "enable", UNIT]
    restart = [tool, "--user", "restart", UNIT]
    if dry_run:
        out(f"Would write {target}:\n")
        out(text)
        out(f"Would write {record_path(home)}, then run:")
        for argv in (reload, enable, restart):
            out("  " + shlex.join(argv))
        return 0
    (home / "logs").mkdir(parents=True, exist_ok=True)
    target.parent.mkdir(parents=True, exist_ok=True)
    temp = target.with_name(target.name + ".tmp")
    temp.write_text(text, encoding="utf-8")
    os.replace(temp, target)
    write_json(record_path(home), {"label": UNIT, "kind": "systemd", "unit": str(target), "domain": "user",
                                   "repo": str(repo), "uv": uv, "port": port, "home": str(home),
                                   "installed_at": _now()})
    reinstall = run(active).returncode == 0  # already running: the restart below stops its server first
    held = not reinstall and answering(port)
    for argv in (reload, enable):
        result = run(argv)
        if result.returncode != 0:
            out(f"Wrote {_shown(target)}, but `systemctl {shlex.join(argv[1:])}` failed: {_said(result)}")
            return 1
    result = run(restart)
    if result.returncode != 0:
        out(f"Wrote and enabled {_shown(target)}, but systemd couldn't start it: {_said(result)}")
        return 1
    out("Installed the Hyprtown server as a login item (a systemd user service): it starts now, at every graphical "
        "login, and again if it stops.")
    out(f"  unit      {_shown(target)}")
    out(f"  runs      {shlex.join([uv, 'run', '--project', str(repo / 'sidecar'), 'agora-sidecar'])}")
    out(f"  in        {repo}")
    out(f"  home      {_shown(home)}   port {port}")
    out(f"  log       {_shown(home / 'logs' / 'server.log')}")
    if settings:
        out(f"  settings  {' '.join(f'{name}={value}' for name, value in settings.items())}  (from this shell)")
    out("  API key   the server reads the keyring item anthropic-api-key itself; nothing secret is in the unit")
    if reinstall:
        out("It was already installed: the service's server restarted with these settings.")
    if held:
        out(f"Another server (one you started by hand?) is answering on port {port}, so the service's server stepped "
            "aside. Stop that one once nothing is running (Ctrl-C in its terminal), then press Start in the world, "
            f"or run: systemctl --user start {UNIT}")
    out("Check on it with: uv run --project sidecar agora-sidecar --status")
    return 0


def uninstall_systemd(*, dry_run: bool = False, run: Run = _run, units: Path | None = None,
                      home: Path | None = None, out: Out = print) -> int:
    target = unit_path(units)
    records = {record_path(home)}
    try:
        installed_home = read_unit(target)["env"].get("AGORA_HOME")
        if installed_home:
            records.add(Path(installed_home) / RECORD)
    except (OSError, ValueError):
        pass
    tool = systemctl()
    active = [tool, "--user", "is-active", "--quiet", UNIT]
    disable = [tool, "--user", "disable", "--now", UNIT]
    reload = [tool, "--user", "daemon-reload"]
    if dry_run:
        out(f"Would run:\n  {shlex.join(disable)}")
        out("Would remove " + ", ".join(str(path) for path in [target, *sorted(records)]))
        out(f"Then run:\n  {shlex.join(reload)}")
        return 0
    existed = target.exists()
    stopped = run(active).returncode == 0
    run(disable)  # stops its server and takes it out of the session's start
    target.unlink(missing_ok=True)
    for record in records:
        record.unlink(missing_ok=True)
    run(reload)
    if stopped:
        out("Stopped the login item's Hyprtown server and removed the login item. Start the server from the world, or "
            "in a terminal: uv run --project sidecar agora-sidecar")
    elif existed:
        out("Removed the login item (it wasn't running).")
    else:
        out("There was no login item to remove.")
    return 0


def systemd_state(run: Run = _run) -> dict:
    """What systemd says about the service: loaded or not, enabled or not, and its state, pid and last exit status."""
    result = run([systemctl(), "--user", "show", UNIT,
                  "--property=LoadState,UnitFileState,ActiveState,SubState,MainPID,ExecMainStatus"])
    if result.returncode != 0:
        return {"loaded": False}
    values = {}
    for line in (result.stdout or "").splitlines():
        key, sep, value = line.partition("=")
        if sep:
            values[key.strip()] = value.strip()
    if values.get("LoadState") != "loaded":
        return {"loaded": False}
    return {"loaded": True, "enabled": values.get("UnitFileState") == "enabled",
            "state": values.get("ActiveState", ""), "sub": values.get("SubState", ""),
            "pid": values.get("MainPID", "0"), "last exit code": values.get("ExecMainStatus", "?")}


def status_systemd(*, run: Run = _run, units: Path | None = None, home: Path | None = None, environ=os.environ,
                   out: Out = print) -> int:
    target = unit_path(units)
    port = int(environ.get("AGORA_PORT") or DEFAULT_PORT)
    home = Path(home or agora_home())
    if target.exists():
        try:
            unit = read_unit(target)
        except (OSError, ValueError):
            unit = {"env": {}, "exec": "?", "dir": "?"}
        port = int(unit["env"].get("AGORA_PORT", DEFAULT_PORT))
        home = Path(unit["env"].get("AGORA_HOME") or home)
        out(f"Login item: installed as a systemd user service ({_shown(target)})")
        out(f"  runs     {unit['exec']}")
        out(f"  in       {unit['dir']}")
        out(f"  home     {_shown(home)}   port {port}")
        state = systemd_state(run)
        if not state["loaded"]:
            out(f"  systemd  not loaded: it won't start at login. Load it again with: {INSTALL}")
        else:
            login = "" if state["enabled"] else f" (disabled: it won't start at login; systemctl --user enable {UNIT})"
            if state["state"] == "active":
                out(f"  systemd  running, pid {state['pid']}{login}")
            else:
                out(f"  systemd  {state['state'] or 'inactive'}, not running (last exit code {state['last exit code']})"
                    f"{login}; the world's Start button starts it, or: systemctl --user start {UNIT}")
    else:
        out(f"Login item: not installed. To start the server at login and keep it running: {INSTALL}")
    return server_status(port, home, out)
