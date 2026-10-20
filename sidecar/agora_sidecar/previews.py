"""A project's live preview (DECISIONS 205): its site, served by the Agora server at an address of its own that only that
project's screen in the world opens.

An entry's `preview` (projects.check_entry) names the folder to serve and, optionally, the npm script that builds it:

    "preview": {"static": "site/"}                              served from the owner's checkout as it is
    "preview": {"build": "npm run build", "static": "dist/"}    built from the owner's checkout, then served

The build is a Node run in node_command's sandbox (node_tools.run): the owner's checkout through an overlay whose writes
vanish, its packages (installed from its lockfile by node_tools.install, never written back) read-only, no network,
nothing of the home folder, and one writable folder of Agora's (AGORA_HOME/projects/previews/<id>/<commit>-<n>) bound
where the build writes `static`. It runs when the preview is first asked for after the server starts (the screen opening
its address) and again whenever the checkout's commit changes (the desks' look, every 30 s), so what it shows is what
was merged. Nothing a task made shows before a merge: the preview is built only from the owner's checkout.

Where: http://<id>-<key>.preview.localhost:<port>/, the Agora server's own port under a host name of the project's.
Chromium takes *.localhost to this computer by itself; the host name makes it an origin of its own, apart from the
server's pages (127.0.0.1) and from every other project's. `key` is made fresh at each start and sent only to an
authenticated world (the desks message), so nothing else on this computer finds the address. The browser host lets the
profile `preview-<id>` load only that origin (http only, no WebSocket), with nothing kept and no downloads, file choosers
or new windows; the owner's profile never loads anything at the server's port, and the agents' only the record pages
(browser/protocol/src/policy.rs). A request with a preview host name is answered here and never goes on to the world's
WebSocket handshake.

What is served: plain files inside the folder (no link out of it, no dotfiles, at most MAX_FILE each), index.html for a
folder, every answer no-store with a Content-Security-Policy that keeps the page to its own origin.
"""
from __future__ import annotations

import asyncio
import contextlib
import hmac
import html
import logging
import os
import re
import secrets
import shutil
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Awaitable, Callable
from urllib.parse import unquote

from . import node_tools, projects
from .store import agora_home

log = logging.getLogger("agora")

SUFFIX = ".preview.localhost"
LABEL = re.compile(r"^([a-z][a-z0-9-]{1,40})-([0-9a-f]{16})$")
MAX_FILE = 64 * 1024 * 1024
BUILD_TIMEOUT = 10 * 60
RETRY_FAILED = 120.0  # a failed build of the same commit is tried again on demand after this long
KEEP = 2
TYPES = {
    ".html": "text/html; charset=utf-8", ".htm": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8",
    ".mjs": "text/javascript; charset=utf-8", ".css": "text/css; charset=utf-8", ".json": "application/json",
    ".map": "application/json", ".geojson": "application/geo+json", ".topojson": "application/json",
    ".csv": "text/csv; charset=utf-8", ".txt": "text/plain; charset=utf-8", ".xml": "application/xml",
    ".svg": "image/svg+xml", ".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".gif": "image/gif",
    ".webp": "image/webp", ".avif": "image/avif", ".ico": "image/x-icon", ".wasm": "application/wasm",
    ".pbf": "application/x-protobuf", ".mvt": "application/vnd.mapbox-vector-tile", ".woff2": "font/woff2",
    ".woff": "font/woff", ".ttf": "font/ttf", ".otf": "font/otf", ".pmtiles": "application/octet-stream",
}
HEADERS = {
    # Its own origin only (the browser host holds the same line); scripts, workers and WebAssembly from there.
    "Content-Security-Policy": "default-src 'self' data: blob:; script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval' "
                               "blob:; style-src 'self' 'unsafe-inline' data: blob:; object-src 'none'; base-uri 'self'; "
                               "form-action 'none'; frame-ancestors 'none'",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
    "Cache-Control": "no-store",
    "Cross-Origin-Resource-Policy": "same-origin",
}


@dataclass
class Answer:
    status: int
    body: bytes
    content_type: str = "text/html; charset=utf-8"
    headers: dict = field(default_factory=lambda: dict(HEADERS))


@dataclass
class State:
    state: str = "idle"  # idle (not asked for yet), building, ready, failed, empty (no folder to serve yet)
    detail: str = ""
    commit: str = ""
    folder: Path | None = None
    at: float = 0.0
    wanted: bool = False


class Previews:
    def __init__(self, on_change: Callable[[], Awaitable[None]] | None = None):
        self.key = secrets.token_hex(8)
        self.port = 0  # the server's own port, set when it starts
        self.states: dict[str, State] = {}
        self.building: dict[str, asyncio.Task] = {}
        self.on_change = on_change  # the desks message is sent again (desks.Desks.broadcast)

    # ---- where -----------------------------------------------------------------------------------------------------

    def host(self, project_id: str) -> str:
        return f"{project_id}-{self.key}{SUFFIX}"

    def url(self, project_id: str) -> str:
        return f"http://{self.host(project_id)}:{self.port}/"

    def field(self, entry: dict) -> dict | None:
        """The desks message's `preview` for a desk (desks.Desks.snapshot): where its screen opens it, in which browser
        profile, and how its build stands; None without a preview or before the server has a port."""
        if not entry.get("preview") or not self.port:
            return None
        state = self.states.get(entry["id"]) or State()
        return {"url": self.url(entry["id"]), "profile": f"preview-{entry['id']}", "state": state.state,
                "detail": state.detail[:300], "commit": state.commit[:12],
                "built": bool(entry["preview"].get("build"))}

    # ---- answering -------------------------------------------------------------------------------------------------

    def answer(self, host: str, path: str, wanted_range: str = "") -> Answer | None:
        """The answer to a request whose Host is a preview's, or None for any other request (the server's own pages and
        the WebSocket handshake go on)."""
        name = host.strip().lower().rsplit(":", 1)[0] if not host.strip().startswith("[") else ""
        if not name.endswith(SUFFIX):
            return None
        match = LABEL.match(name[:-len(SUFFIX)])
        port = host.strip().rsplit(":", 1)[1] if ":" in host else ""
        if not match or not hmac.compare_digest(match[2], self.key) or (self.port and port != str(self.port)):
            return missing()
        entry = projects.entry(match[1])
        if entry is None or not entry.get("preview") or entry["id"] == projects.LAB_PROJECT:
            return missing()
        state = self.want(entry)
        # The last build is served while a newer commit's builds (or if that one failed: the screen's bar says so).
        if state.folder is None or state.state == "empty":
            return self.waiting(entry, state)
        return serve_file(state.folder, path, wanted_range)

    def waiting(self, entry: dict, state: State) -> Answer:
        name = html.escape(entry["name"])
        if state.state == "failed":
            text = (f"<h1>The preview of {name} didn't build</h1><pre>{html.escape(state.detail[:600])}</pre>"
                    "<p>It builds again when the project's next change is applied.</p>")
            return Answer(500, page(name, text, refresh=0))
        if state.state == "empty":
            return Answer(404, page(name, f"<h1>{name} has no site yet</h1><p>{html.escape(state.detail)}</p>",
                                    refresh=10))
        return Answer(503, page(name, f"<h1>Building the preview of {name}…</h1><p>From commit "
                                      f"{html.escape(state.commit[:12] or 'its newest')}, in the sandbox.</p>", refresh=2))

    # ---- building --------------------------------------------------------------------------------------------------

    def want(self, entry: dict) -> State:
        """The preview was asked for: it is kept up to date from now on (refresh), and built now if it has nothing to
        show yet. A ready one is served as it is: each of its files' requests costs no look at the checkout."""
        state = self.states.setdefault(entry["id"], State())
        state.wanted = True
        if state.state != "ready":
            self._start(entry, state)
        return state

    def _start(self, entry: dict, state: State) -> None:
        task = self.building.get(entry["id"])
        if task is not None and not task.done():
            return
        root = projects.root(entry)
        if not entry["preview"].get("build"):
            folder = root / entry["preview"]["static"]
            if folder.is_dir() and not folder.is_symlink():
                state.state, state.folder, state.detail = "ready", folder, ""
            else:
                state.state, state.folder = "empty", None
                state.detail = f"There's nothing at {entry['preview']['static']} in the project yet."
            return
        commit = head(root)
        if commit and commit == state.commit and state.state in ("ready", "building"):
            return
        if commit and commit == state.commit and state.state == "failed" and time.time() - state.at < RETRY_FAILED:
            return
        with contextlib.suppress(RuntimeError):
            loop = asyncio.get_running_loop()
            state.state, state.commit, state.detail, state.at = "building", commit, "", time.time()
            self.building[entry["id"]] = loop.create_task(self._build(entry, state, commit))

    async def refresh(self) -> None:
        """The desks' look (every 30 s): a preview asked for since the server started is built again when its project's
        commit changed."""
        for project_id, state in list(self.states.items()):
            entry = projects.entry(project_id)
            if entry is not None and entry.get("preview") and state.wanted:
                before = (state.state, state.commit)
                self._start(entry, state)
                if (state.state, state.commit) != before:
                    await self._changed()

    async def _build(self, entry: dict, state: State, commit: str) -> None:
        await self._changed()
        try:
            folder, detail = await build(entry, commit)
        except Exception as error:  # a preview that can't build says so on its screen; the server goes on
            log.exception("the preview of %s couldn't build", entry["id"])
            folder, detail = None, f"Hyprtown server error: {error}"
        if state.commit != commit:
            return  # a newer commit's build took over
        state.at = time.time()
        if folder is None:
            state.state, state.detail = "failed", detail
        else:
            old = state.folder
            state.state, state.folder, state.detail = "ready", folder, ""
            if old is not None and old != folder and _within(old, previews_root()):
                await asyncio.to_thread(_prune, previews_root() / entry["id"], folder)
        await self._changed()

    async def _changed(self) -> None:
        if self.on_change is not None:
            with contextlib.suppress(Exception):
                await self.on_change()


def previews_root() -> Path:
    return agora_home() / "projects" / "previews"


def head(root: Path) -> str:
    from . import workspace as ws_module
    try:
        return ws_module.git(root, "rev-parse", "--verify", "HEAD^{commit}")
    except Exception:
        return ""


def _within(path: Path, folder: Path) -> bool:
    real, inside = os.path.realpath(path), os.path.realpath(folder)
    return real == inside or real.startswith(inside + "/")


def _prune(folder: Path, keep: Path) -> None:
    built = sorted((p for p in folder.iterdir() if p.is_dir() and p != keep), key=lambda p: p.stat().st_mtime,
                   reverse=True)
    for old in built[KEEP - 1:]:
        shutil.rmtree(old, ignore_errors=True)


async def build(entry: dict, commit: str) -> tuple[Path | None, str]:
    """The entry's preview build, from the owner's checkout in node_command's sandbox: (the folder it wrote, "") or
    (None, why not)."""
    root = projects.root(entry)
    package = root / entry["node"]["folder"]
    out = previews_root() / entry["id"]
    logs = out / "logs"
    logs.mkdir(parents=True, exist_ok=True)
    packages = await node_tools.install(entry["id"], package, logs, write_lock=False)
    if not packages["ok"]:
        return None, f"Its packages couldn't be installed: {packages['summary']}"
    target = out / f"{(commit or 'checkout')[:12]}-{secrets.token_hex(3)}"
    target.mkdir(parents=True)
    try:
        result = await node_tools.run(entry["preview"]["build"], copy=root, package=package, modules=packages["modules"],
                                      out=logs, name="build", timeout=BUILD_TIMEOUT,
                                      output=(root / entry["preview"]["static"].rstrip("/"), target))
    except ValueError as error:  # node_tools.NodeRefused too
        shutil.rmtree(target, ignore_errors=True)
        return None, f"`{entry['preview']['build']}` didn't run: {error}"
    if result.code != 0 or result.timed_out:
        shutil.rmtree(target, ignore_errors=True)
        said = [line for line in result.output.splitlines() if line.strip()][-6:]
        return None, ("its build timed out" if result.timed_out else
                      f"`{entry['preview']['build']}` failed (exit {result.code}): " + " / ".join(said))[:600]
    if not any(target.iterdir()):
        shutil.rmtree(target, ignore_errors=True)
        return None, f"`{entry['preview']['build']}` wrote nothing in {entry['preview']['static']}"
    return target, ""


# ---- files ---------------------------------------------------------------------------------------------------------

def serve_file(folder: Path, path: str, wanted_range: str = "") -> Answer:
    """A plain file inside `folder` for a request path, or 404: no link leading out of it, no dotfiles or dot-folders,
    index.html for a folder. One byte range (`Range: bytes=a-b`) is answered with 206: a map's own PMTiles file is
    read that way."""
    raw = path.split("?", 1)[0].split("#", 1)[0]
    if not raw.startswith("/") or len(raw) > 1024:
        return missing()
    parts = [unquote(part) for part in raw.split("/")[1:]]
    if any(p in (".", "..") or p.startswith(".") or "/" in p or "\\" in p or "\0" in p for p in parts if p) \
            or any(not p for p in parts[:-1]):
        return missing()
    target = Path(folder).joinpath(*[p for p in parts if p])
    if target.is_dir():
        target = target / "index.html"
    if not _within(target, folder) or not target.is_file():
        return missing()
    kind = TYPES.get(target.suffix.lower(), "application/octet-stream")
    span = re.match(r"^bytes=(\d{0,15})-(\d{0,15})$", wanted_range.strip())
    try:
        size = target.stat().st_size
        if span and (span[1] or span[2]):
            start, end = (int(span[1]), int(span[2] or size - 1)) if span[1] else (max(0, size - int(span[2])), size - 1)
            end = min(end, size - 1)
            if start > end or end - start + 1 > MAX_FILE:
                return Answer(416, b"", kind, {**HEADERS, "Content-Range": f"bytes */{size}"})
            with open(target, "rb") as handle:
                handle.seek(start)
                body = handle.read(end - start + 1)
            return Answer(206, body, kind, {**HEADERS, "Content-Range": f"bytes {start}-{end}/{size}",
                                            "Accept-Ranges": "bytes"})
        if size > MAX_FILE:
            return Answer(413, page("Too large", "<h1>That file is too large to preview here</h1>"))
        body = target.read_bytes()
    except OSError:
        return missing()
    return Answer(200, body, kind, {**HEADERS, "Accept-Ranges": "bytes"})


def missing() -> Answer:
    return Answer(404, page("Not found", "<h1>Not found</h1>"))


def page(title: str, body: str, refresh: int = 0) -> bytes:
    meta = f'<meta http-equiv="refresh" content="{refresh}">' if refresh else ""
    return (f'<!doctype html><html lang="en"><head><meta charset="utf-8">{meta}<title>{title}</title><style>'
            "body{font:20px/1.5 system-ui,sans-serif;background:#1b1d1f;color:#e9e6e0;margin:3rem}"
            "h1{font-size:28px;font-weight:600}pre{white-space:pre-wrap;color:#b9b4ab}</style></head><body>"
            f"{body}</body></html>").encode("utf-8")
