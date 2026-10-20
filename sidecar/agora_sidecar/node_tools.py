"""Node for project desks (DECISIONS 205): a desk's npm scripts as checks, its packages installed from its lockfile, and
the runs both need, each in its own bubblewrap sandbox (sandbox_linux.node_command, sandbox_linux.npm_command).

Some tasks need Node: Python is the default, not the only option.

An entry with `node` settings (projects.check_entry) may name these as checks, and as its preview's build:

    npm test [-- args]          the package's "test" script
    npm run <name> [-- args]    any of its scripts
    node <file>.js [args]       one of its own JavaScript files

Never a shell line, and never npm or a shell to run them: npm would hand a script's line to `sh -c`. script_argv reads
the script from the copy's package.json and turns it into an argument list for Node: its leading NAME=value words become
its environment, then either `node …`, a program of the project's own installed packages (node_modules/.bin/<name>, only
when it is JavaScript: run as `node <its file>`), or one of the project's own .js files. A line with anything a shell
would have to do (&&, ||, |, ;, redirects, $ or backticks, subshells) is refused, saying to split it into checks.
"pre" and "post" scripts are not run. A program those run may start others (Node starting Node, esbuild's own binary),
all inside the same sandbox: the project's own tools, nothing of the system's but Node.

The install (install()): `npm ci` from package-lock.json, install scripts off, in a staging folder of Agora's holding
copies of the two files and nothing else of the project, with the network for npm's own download only (npm_command). A
missing or stale lockfile is written first (`npm install --package-lock-only`, the same sandbox) and, in a task's copy,
copied back there, so it is part of the change the owner's rules check. The packages live in Agora's records, one folder
per lockfile (AGORA_HOME/projects/node/<project>/<hash>/node_modules, the newest few kept), never in the owner's checkout,
and are bound read-only into each run. Nothing installed runs with the network: checks and builds are offline.
"""
from __future__ import annotations

import asyncio
import hashlib
import json
import os
import re
import secrets
import shlex
import shutil
import sys
import time
from pathlib import Path

from .store import agora_home

INSTALL_TIMEOUT = 10 * 60
MAX_MANIFEST = 4 * 1024 * 1024
KEEP = 3  # installed lockfiles kept per project
SCRIPT = re.compile(r"^[A-Za-z0-9][A-Za-z0-9:._-]{0,60}$")
BIN = re.compile(r"^[A-Za-z0-9@][A-Za-z0-9._@/-]{0,80}$")
JS_FILE = re.compile(r"^(?:\./)?[A-Za-z0-9_][A-Za-z0-9_./-]{0,160}\.(?:js|mjs|cjs)$")
ASSIGN = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)=(.*)$", re.S)
SHELL_WORDS = re.compile(r"^[;&|<>()]+$")
DEPENDENCY_FIELDS = ("dependencies", "devDependencies", "optionalDependencies", "peerDependencies")
_locks: dict[str, asyncio.Lock] = {}


class NodeRefused(ValueError):
    """A command or script the sandbox won't run, in plain words."""


# ---- the entry's commands ----------------------------------------------------------------------------------------

def check_words(command: object) -> tuple:
    """An entry's Node command as ("script", name, extra args) or ("node", args), or NodeRefused. One command line, never
    a shell line."""
    if not isinstance(command, str) or not 1 <= len(command) <= 300:
        raise NodeRefused("a command is one command line, up to 300 characters")
    try:
        words = shlex.split(command)
    except ValueError:
        raise NodeRefused(f"{command!r} isn't one command line") from None
    if not words or any(SHELL_WORDS.match(w) or "\0" in w for w in words):
        raise NodeRefused(f"{command!r}: one command, no pipes or redirects")
    first, rest = words[0], words[1:]
    if first == "npm":
        if rest[:1] == ["test"] or rest[:1] == ["t"]:
            name, extra = "test", rest[1:]
        elif rest[:1] in (["run"], ["run-script"]) and len(rest) >= 2:
            name, extra = rest[1], rest[2:]
        else:
            raise NodeRefused(f"{command!r}: only `npm test` and `npm run <script>` run in the sandbox")
        if not SCRIPT.match(name):
            raise NodeRefused(f"{command!r}: {name!r} isn't a script's name")
        if extra and extra[0] == "--":
            extra = extra[1:]
        elif extra:
            raise NodeRefused(f"{command!r}: a script's own arguments come after --")
        return ("script", name, tuple(extra))
    if first == "node":
        if not rest or not JS_FILE.match(rest[0]) or ".." in rest[0].split("/"):
            raise NodeRefused(f"{command!r}: node runs one of the project's own .js files")
        return ("node", tuple(rest))
    raise NodeRefused(f"{command!r}: only npm test, npm run <script> or node <file>.js run with Node")


def is_node_command(command: object) -> bool:
    return isinstance(command, str) and command.strip().split(" ", 1)[0] in ("npm", "node")


def package_json(folder: Path) -> dict:
    path = Path(folder) / "package.json"
    if not path.is_file() or path.is_symlink() or path.stat().st_size > MAX_MANIFEST:
        raise NodeRefused("there's no package.json" if not path.exists() else "package.json isn't a plain file")
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        raise NodeRefused("package.json isn't valid JSON") from None
    if not isinstance(data, dict):
        raise NodeRefused("package.json isn't an object")
    return data


def _javascript(path: Path) -> bool:
    if path.suffix in (".js", ".mjs", ".cjs"):
        return True
    try:
        with open(path, "rb") as handle:
            first = handle.readline(200)
    except OSError:
        return False
    return first.startswith(b"#!") and b"node" in first


def script_argv(package: Path, modules: Path | None, words: tuple, seen: Path | None = None) -> tuple[list[str], dict]:
    """(Node's arguments, the script's own environment) for check_words' result, read from the package.json in
    `package` and the installed packages in `modules` (Agora's node_modules, seen in the sandbox at
    `seen`/node_modules; `seen` is the package folder's path inside the sandbox, `package` by default)."""
    seen = Path(seen or package)
    if words[0] == "node":
        return list(words[1]), {}
    _, name, extra = words
    scripts = package_json(package).get("scripts")
    line = scripts.get(name) if isinstance(scripts, dict) else None
    if not isinstance(line, str) or not line.strip():
        raise NodeRefused(f"package.json has no {name!r} script")
    if any(c in line for c in "$`\n\\") or len(line) > 1000:
        raise NodeRefused(f"the {name!r} script needs a shell ($, backticks or line breaks); write it as one plain "
                          "command")
    lexer = shlex.shlex(line, posix=True, punctuation_chars=True)
    lexer.whitespace_split = True
    try:
        parts = list(lexer)
    except ValueError:
        raise NodeRefused(f"the {name!r} script isn't one command line") from None
    if any(SHELL_WORDS.match(p) for p in parts):
        raise NodeRefused(f"the {name!r} script is more than one command (&&, ||, |, ;, redirects); make each its own "
                          "script and its own check")
    env: dict[str, str] = {}
    while parts and ASSIGN.match(parts[0]):
        key, value = ASSIGN.match(parts.pop(0)).groups()
        env[key] = value
    if not parts:
        raise NodeRefused(f"the {name!r} script runs nothing")
    program, args = parts[0], [*parts[1:], *extra]
    if program == "node":
        return args, env
    if JS_FILE.match(program) and ".." not in program.split("/"):
        target = Path(package) / program
        if not target.is_file() or target.is_symlink():
            raise NodeRefused(f"the {name!r} script runs {program}, which isn't a file in the project")
        return [str(seen / program.removeprefix("./")), *args], env
    if not BIN.match(program) or modules is None:
        raise NodeRefused(f"the {name!r} script runs {program!r}, which isn't node, a .js file of the project or a "
                          "program of its installed packages")
    link = Path(modules) / ".bin" / program
    real = Path(os.path.realpath(link))
    inside = os.path.realpath(modules)
    if not link.exists() or not str(real).startswith(inside + "/") or not real.is_file():
        raise NodeRefused(f"the {name!r} script runs {program!r}, which none of the project's installed packages has "
                          "(is it in package.json and package-lock.json?)")
    if not _javascript(real):
        raise NodeRefused(f"the {name!r} script runs {program!r}, which isn't JavaScript; only Node runs here")
    return [str(seen / "node_modules" / os.path.relpath(real, inside)), *args], env


# ---- the install -------------------------------------------------------------------------------------------------

def store_root(project_id: str) -> Path:
    return agora_home() / "projects" / "node" / project_id


def _key(package: bytes, lock: bytes) -> str:
    return hashlib.sha256(package + b"\0" + lock).hexdigest()[:16]


def _has_dependencies(data: dict) -> bool:
    return any(isinstance(data.get(field), dict) and data[field] for field in DEPENDENCY_FIELDS)


def _settings_folder() -> Path:
    """Two empty files npm reads as its user and global settings, so the owner's ~/.npmrc never applies."""
    folder = agora_home() / "projects" / "node" / ".npm-settings"
    folder.mkdir(parents=True, exist_ok=True)
    for name in ("user-npmrc", "global-npmrc"):
        path = folder / name
        if not path.exists() or path.stat().st_size:
            path.write_text("", encoding="utf-8")
    return folder


async def _npm(words: list[str], staging: Path, cache: Path, out: Path, name: str):
    from . import sandbox, sandbox_linux
    command = sandbox_linux.npm_command(words, staging=staging, cache=cache, config=_settings_folder())
    return await sandbox._supervise(command, cwd=staging, env={}, out=out, name=name, timeout=INSTALL_TIMEOUT,
                                    done_marker="", stdin=asyncio.subprocess.DEVNULL)


def _prune(root: Path, keep: Path) -> None:
    done = sorted((p for p in root.iterdir() if (p / ".agora-installed").exists() and p != keep),
                  key=lambda p: (p / ".agora-installed").stat().st_mtime, reverse=True)
    for old in done[KEEP - 1:]:
        shutil.rmtree(old, ignore_errors=True)
    for stale in root.glob("staging-*"):
        if time.time() - stale.stat().st_mtime > INSTALL_TIMEOUT * 2:
            shutil.rmtree(stale, ignore_errors=True)


async def install(project_id: str, package: Path, out: Path, write_lock: bool = False) -> dict:
    """The project's packages for the package.json in `package`: {"ok", "modules" (a node_modules folder, or None when
    it has no dependencies), "summary", "detail", "lock_written"}. `write_lock`: a task's copy, where a lockfile npm had
    to write (none yet, or out of step with package.json) is copied back. Never raises for npm's own failures."""
    from . import sandbox_linux
    if not sys.platform.startswith("linux"):
        return {"ok": False, "modules": None, "summary": "did not run: Node runs only in bubblewrap's sandbox (Linux)",
                "detail": "", "lock_written": False}
    problem = sandbox_linux.problem()
    if problem:
        return {"ok": False, "modules": None, "summary": f"did not run: the sandbox can't run here ({problem})",
                "detail": "", "lock_written": False}
    try:
        data = package_json(package)
        sandbox_linux.node_runtime()
    except (NodeRefused, ValueError) as error:
        return {"ok": False, "modules": None, "summary": f"did not run: {error}", "detail": "", "lock_written": False}
    lock_path = Path(package) / "package-lock.json"
    lock = lock_path.read_bytes() if lock_path.is_file() and not lock_path.is_symlink() else b""
    if not _has_dependencies(data):
        return {"ok": True, "modules": None, "summary": "no packages to install", "detail": "", "lock_written": False}
    manifest = (Path(package) / "package.json").read_bytes()
    root = store_root(project_id)
    root.mkdir(parents=True, exist_ok=True)
    out.mkdir(parents=True, exist_ok=True)
    async with _locks.setdefault(project_id, asyncio.Lock()):
        ready = root / _key(manifest, lock)
        if (ready / ".agora-installed").exists():
            return {"ok": True, "modules": ready / "node_modules", "summary": "packages already installed",
                    "detail": "", "lock_written": False}
        staging = root / f"staging-{secrets.token_hex(4)}"
        staging.mkdir()
        cache = root.parent / ".npm-cache"
        cache.mkdir(exist_ok=True)
        try:
            (staging / "package.json").write_bytes(manifest)
            if lock:
                (staging / "package-lock.json").write_bytes(lock)
            said = []
            if not lock:
                result = await _npm(["install", "--package-lock-only"], staging, cache, out, "npm-lock")
                said.append(result.output)
                if result.code != 0 or result.timed_out:
                    return _failed("npm couldn't write package-lock.json", result)
            result = await _npm(["ci"], staging, cache, out, "npm-ci")
            said.append(result.output)
            if (result.code != 0 and not result.timed_out and lock
                    and re.search(r"in sync|package-lock\.json|lockfile", result.output, re.I)):
                result = await _npm(["install", "--package-lock-only"], staging, cache, out, "npm-lock")
                if result.code == 0 and not result.timed_out:
                    result = await _npm(["ci"], staging, cache, out, "npm-ci")
                said.append(result.output)
            if result.code != 0 or result.timed_out:
                return _failed("npm couldn't install the packages", result)
            new_lock = (staging / "package-lock.json").read_bytes()
            written = False
            if new_lock != lock and write_lock:
                if lock_path.is_symlink():
                    return _failed("package-lock.json is a link", result)
                lock_path.write_bytes(new_lock)
                written = True
            # Found again by what the folder held: the lockfile now in the copy, or the one it had (none, or stale).
            final = root / _key(manifest, new_lock if written else lock)
            (staging / ".agora-installed").write_text(time.strftime("%Y-%m-%dT%H:%M:%S"), encoding="utf-8")
            if final.exists():
                shutil.rmtree(staging, ignore_errors=True)
            else:
                os.rename(staging, final)
            _prune(root, final)
            count = sum(1 for p in (final / "node_modules").glob("*") if not p.name.startswith(".")) \
                + sum(1 for p in (final / "node_modules").glob("@*/*"))
            return {"ok": True, "modules": final / "node_modules",
                    "summary": f"{count} packages installed with npm ci (install scripts off)"
                               + ("; package-lock.json written" if written else ""),
                    "detail": "", "lock_written": written}
        finally:
            if staging.exists():
                shutil.rmtree(staging, ignore_errors=True)


def _failed(summary: str, result) -> dict:
    lines = [line for line in (result.output or "").splitlines() if line.strip()][-30:]
    return {"ok": False, "modules": None, "summary": "timed out" if result.timed_out else summary,
            "detail": "\n".join(lines), "lock_written": False}


# ---- a run -------------------------------------------------------------------------------------------------------

async def run(command: str, *, copy: Path, package: Path, modules: Path | None, out: Path, name: str, timeout: float,
              output: tuple[Path, Path] | None = None):
    """One Node command (check_words) in node_command's sandbox: the copy through an overlay whose writes vanish, the
    packages read-only, `output` the one writable place, no network. Returns sandbox.Result; NodeRefused or ValueError
    when it can't run."""
    from . import sandbox, sandbox_linux
    words = check_words(command)
    real, _prefix = sandbox_linux.node_runtime()
    argv, script_env = script_argv(package, modules, words)
    bwrap = sandbox_linux.node_command([real, *argv], worktree=copy, package=package, env=dict(os.environ),
                                       modules=modules, output=output, script_env=script_env)
    out.mkdir(parents=True, exist_ok=True)
    return await sandbox._supervise(bwrap, cwd=copy, env={}, out=out, name=name, timeout=timeout, done_marker="",
                                    stdin=asyncio.subprocess.DEVNULL)
