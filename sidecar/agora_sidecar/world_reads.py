"""The Mason's reads in conversation (harness batch 2): the world's committed code and docs,
recent commits and one commit's change, so "why isn't X in the world?" or "what did you change?" needs no task.

Read-only, and only what is committed: every read goes through git at the checkout's HEAD (`git show HEAD:<path>`,
`git grep … HEAD`, `git log`, `git show <commit>`), never the working tree, so nothing uncommitted, untracked or
gitignored (a key, a local record) can be read, and no link can lead outside. Only the places in READABLE, by suffix:
the world's code, tests and tools, its docs and data, the server's code (the Mason can't change it, but can explain
it), never docs/research/ (pages from the web: other people's words). All of it is the owner's and the agents' own
committed text, so reading it doesn't taint the turn.
"""
from __future__ import annotations

import re
import subprocess

from . import workspace as ws_module

READABLE = (("scripts/", (".gd",)), ("shaders/", (".gdshader", ".gdshaderinc")), ("tests/", (".gd",)),
            ("tools/", (".gd", ".py", ".sh", ".md", ".json")), ("docs/", (".md",)), ("data/", (".json", ".md")),
            ("sidecar/agora_sidecar/", (".py",)), ("sidecar/tests/", (".py",)),
            ("README.md", (".md",)), ("SETUP.md", (".md",)), ("project.godot", (".godot",)))
NOT_READABLE = re.compile(r"^docs/research/")
PAGE_LINES = 300
MAX_HITS = 60
MAX_DIFF = 12000
COMMIT = re.compile(r"^(?:[0-9a-f]{7,40}|HEAD(?:~[0-9]{1,2})?)$")
PATTERN_CHARS = 200


class ReadError(ValueError):
    """A read refused or failed, in plain words."""


def _git(*args: str, timeout: float = 10.0) -> str:
    root = ws_module.repo_root()
    try:
        result = subprocess.run([*ws_module.GIT, *args], cwd=root, capture_output=True, text=True, timeout=timeout,
                                env=ws_module._env())
    except subprocess.TimeoutExpired:
        raise ReadError("git took too long; try a narrower read.") from None
    if result.returncode not in (0, 1):  # git grep says 1 for no match
        raise ReadError((result.stderr or "git failed").strip().splitlines()[-1][:200])
    return result.stdout


def readable(path: str) -> bool:
    if NOT_READABLE.search(path):
        return False
    return any((path.startswith(place) if place.endswith("/") else path == place) and path.endswith(kinds)
               for place, kinds in READABLE)


def places() -> str:
    return ", ".join(place for place, _kinds in READABLE)


def normalise(path: object) -> str:
    text = str(path or "").strip().lstrip("./").replace("\\", "/")
    if not text or ".." in text.split("/") or text.startswith("/") or "\n" in text:
        raise ReadError("Give a path relative to the world's repository, like scripts/nordic/stairs.gd.")
    return text


def read(path: object, offset: object = 0) -> str:
    """One committed text file with line numbers, PAGE_LINES at a time from `offset` (a line number, 0-based)."""
    relative = normalise(path)
    if not readable(relative):
        raise ReadError(f"{relative} isn't one of the places you can read: {places()} (never docs/research/).")
    text = _git("show", f"HEAD:{relative}")
    if not text and not _git("ls-tree", "--name-only", "HEAD", "--", relative).strip():
        raise ReadError(f"There's no committed file at {relative}. search_world finds where things are.")
    lines = text.splitlines()
    start = offset if isinstance(offset, int) and not isinstance(offset, bool) and offset > 0 else 0
    page = lines[start:start + PAGE_LINES]
    body = "\n".join(f"{start + n + 1:5d}  {line}" for n, line in enumerate(page))
    more = (f"\n… {len(lines) - start - len(page)} more lines: read again with offset {start + len(page)}."
            if start + len(page) < len(lines) else "")
    return f"{relative} at the committed HEAD, lines {start + 1}–{start + len(page)} of {len(lines)}:\n{body}{more}"


def search(pattern: object, under: object = "") -> str:
    """Lines matching a fixed string (case-insensitive) in the committed readable files, under a folder if given."""
    needle = str(pattern or "").strip()
    if not needle or len(needle) > PATTERN_CHARS or "\n" in needle:
        raise ReadError(f"Give a word or phrase to look for (up to {PATTERN_CHARS} characters).")
    folder = normalise(under) if str(under or "").strip() else ""
    out = _git("grep", "-n", "-I", "-i", "-F", "-e", needle, "HEAD", "--", *( [folder] if folder else ["."]))
    hits = []
    for line in out.splitlines():
        _, _, rest = line.partition(":")  # "HEAD:path:line:text"
        path = rest.split(":", 1)[0]
        if readable(path):
            hits.append(rest[:240])
        if len(hits) >= MAX_HITS:
            break
    if not hits:
        return f"Nothing committed{' under ' + folder if folder else ''} mentions {needle!r} (in the places you can read)."
    return (f"{len(hits)} line{'s' if len(hits) != 1 else ''} mentioning {needle!r}"
            + (f" (the first {MAX_HITS})" if len(hits) >= MAX_HITS else "") + ":\n" + "\n".join(hits))


def status(count: object = 12) -> str:
    """The newest commits on the checkout's branch: id, date, author and subject."""
    n = count if isinstance(count, int) and not isinstance(count, bool) and 1 <= count <= 40 else 12
    log = _git("log", f"-{n}", "--date=format:%d %b %H:%M", "--format=%h %ad %an: %s")
    branch = _git("rev-parse", "--abbrev-ref", "HEAD").strip()
    return f"The world's checkout is on {branch}. Its newest {n} commits:\n{log.strip()}"


def commit(ref: object) -> str:
    """One commit: its message, the files it changed and its change to the readable files (capped)."""
    wanted = str(ref or "").strip()
    if not COMMIT.match(wanted):
        raise ReadError("Give a commit id (7 to 40 hex characters) or HEAD, HEAD~1 … HEAD~99.")
    head = _git("show", "-s", "--date=format:%d %b %Y %H:%M", "--format=%H%n%an, %ad%n%n%B", wanted)
    if not head.strip():
        raise ReadError(f"No commit {wanted}.")
    stat = _git("show", "--stat=120", "--format=", wanted).strip()
    files = [f for f in _git("show", "--name-only", "--format=", wanted).split() if readable(f)]
    diff = _git("show", "--format=", "--unified=3", wanted, "--", *files) if files else ""
    cut = "" if len(diff) <= MAX_DIFF else f"\n… the change goes on ({len(diff) - MAX_DIFF} more characters)."
    return f"{head.strip()}\n\nFiles:\n{stat}\n\nThe change (readable files only):\n{diff[:MAX_DIFF]}{cut}"
