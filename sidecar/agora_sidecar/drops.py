"""The Project Lab's drop folder: records deliveries the Mailman saves, and the handoff that tells the Lab (DECISIONS 145).

When an agency the owner has a public-records request with (a tracked case, foia.py) delivers records by email, the mail
desk (mail.py) saves the files here, only while the Mailman holds mail.attachments.save, and hands them to the Project
Lab with a `handoff` record. The Lab copies them into its own repository's worktree under its own rules; nothing here
reaches the Lab's repository, the network or the email's text.

What is enforced here, in code:

- **Quarantined, never opened.** Files land in AGORA_HOME/drops/lab/<case>/ (folders 0700, files 0400: nobody can run
  one). Only the types records come in: CSV, XLSX, PDF, ZIP, TXT and JSON (`TYPES`), by the name's extension *and* the
  file's first bytes (a PDF must start %PDF-, an XLSX or ZIP must be a zip archive, a text file must hold no NUL byte and
  not start like a program), so a program named data.pdf is refused. Nothing is parsed, run or unpacked: a ZIP stays a
  ZIP. A name is the file's own last path part cleaned to letters, digits and . _ - ( ) and spaces; it can't climb out
  of its folder, start with a dot or replace another file (a second report.csv is report-2.csv).
- **Bounded.** At most MAX_FILE_BYTES a file, MAX_DELIVERY_BYTES and MAX_FILES a delivery, and never when the disk would
  keep less than MIN_FREE_BYTES free.
- **Hashed.** Each file's SHA-256 and size are recorded in the handoff and the case.
- **Links: GET only, public addresses only, allowlisted hosts only, never a login.** A download link from the delivery
  email is fetched only when its host is a known records portal (foia.PORTALS) or the tracked agency's own domain (never
  a free-mail domain), every redirect checked again against the same list; with webread.py's rules for every request
  (http/https on the standard port, no user info, every address public and the connection pinned to it, no cookies,
  credentials or referrer). A link that signs in (`LOGIN`: AutoLogin, a user hash, a user name or password in the
  address) is never fetched, and a link that answers with a web page (a sign-in page) instead of a file is refused: the
  owner fetches those themselves. robots.txt isn't asked: this is one person's own delivery, fetched once, as clicking
  the link would; DAILY_DOWNLOADS caps them.
- **The handoff carries declared fields only** (`CARRIES`): the agency, the case id and reference, each file's name,
  path, size, hash and type, and when it arrived. Never the email's subject, text or sender's words.
"""
from __future__ import annotations

import contextlib
import functools
import hashlib
import json
import logging
import os
import re
import secrets
import shutil
import time
import urllib.parse
from dataclasses import dataclass
from datetime import date
from pathlib import Path
from typing import Callable

from . import foia, webread
from .store import agora_home, write_json

log = logging.getLogger("agora")

DROPS = "drops"
LAB = "lab"
HANDOFFS = "handoffs"
TYPES = {".csv": "text", ".txt": "text", ".json": "text", ".pdf": "pdf", ".xlsx": "zip", ".zip": "zip"}
MIME = {".csv": "text/csv", ".txt": "text/plain", ".json": "application/json", ".pdf": "application/pdf",
        ".xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", ".zip": "application/zip"}
# What a download may answer with: the types above, or a generic binary type (then the extension and first bytes decide).
DOWNLOAD_TYPES = ("text/csv", "text/plain", "application/json", "application/pdf", "application/zip",
                  "application/x-zip-compressed", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                  "application/octet-stream", "binary/octet-stream", "application/vnd.ms-excel", "application/x-download",
                  "application/force-download", "text/comma-separated-values")
MAX_FILE_BYTES = 50 * 1024 * 1024
MAX_DELIVERY_BYTES = 200 * 1024 * 1024
MAX_FILES = 20
MAX_LINKS = 5
MIN_FREE_BYTES = 1024 * 1024 * 1024
DAILY_DOWNLOADS = 30
DOWNLOAD_DEADLINE = 120.0
NAME_CHARS = 100
# Programs and scripts, by their first bytes: never a records file whatever its name says.
PROGRAMS = (b"MZ", b"\x7fELF", b"#!", b"\xca\xfe\xba\xbe", b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe", b"\xfe\xed\xfa")
# A link that signs someone in, or names who they are, is never fetched (the owner's AutoLogin links, 2026-10-08).
LOGIN = re.compile(r"(?i)(auto-?login|log-?in|log-?on|sign-?in|sign-?on|\bsso\b|oauth|saml|password|passwd|"
                   r"userhash|user_?hash|[?&](?:user(?:name)?|email|login|pwd)=)")
URL = re.compile(r"https?://[^\s<>\"'‹›()\[\]{}]+", re.I)
# What a handoff carries to the Lab: nothing else crosses (agent-comms.md §3.7, a route's `carries`).
CARRIES = ("agency", "case_id", "reference", "received_at", "files")
FILE_FIELDS = ("name", "path", "size", "sha256", "type", "source")
USER_AGENT = "Hyprtown-Mailman/0.1 (fetches one person's own public-records delivery, once)"


class Refused(Exception):
    """A file or link not saved, and why, in plain words."""


def drops_root(home: Path | None = None) -> Path:
    return (home or agora_home()) / DROPS / LAB


def case_folder(case_id: str) -> Path:
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,63}", case_id or ""):
        raise Refused("That case has no usable folder name.")
    root = drops_root()
    root.mkdir(parents=True, exist_ok=True, mode=0o700)
    folder = root / case_id
    folder.mkdir(exist_ok=True, mode=0o700)
    os.chmod(root, 0o700)
    os.chmod(folder, 0o700)
    if folder.resolve().parent != root.resolve():
        raise Refused("That case's folder isn't inside the drop folder.")
    return folder


# ---- names and types ------------------------------------------------------------------------------------------------

def safe_name(name: str) -> str:
    """A file's own name, cleaned: its last path part, letters, digits and . _ - ( ) and spaces, no leading dot, at
    most NAME_CHARS, the extension lower-cased. "" when nothing usable is left."""
    name = str(name or "").replace("\\", "/").rsplit("/", 1)[-1]
    name = "".join(ch for ch in name if ch.isprintable())
    name = re.sub(r"[^A-Za-z0-9._() -]+", "_", name).strip(" ._")
    stem, dot, ext = name.rpartition(".")
    if not dot:
        stem, ext = name, ""
    stem = re.sub(r"[._ ]{2,}", "_", stem).strip(" ._")[: NAME_CHARS - 6] or "file"
    return f"{stem}.{ext.lower()}" if ext else stem


def extension(name: str) -> str:
    return ("." + name.rsplit(".", 1)[-1].lower()) if "." in name else ""


def check_type(name: str, data: bytes) -> str:
    """The file's extension if it is a records type and its first bytes agree; else Refused."""
    ext = extension(name)
    kind = TYPES.get(ext)
    if kind is None:
        raise Refused(f"{name or 'a file'}: only CSV, XLSX, PDF, ZIP, TXT and JSON files are saved.")
    head = data[:65536]
    if head.startswith(PROGRAMS):
        raise Refused(f"{name}: it is a program, whatever its name says.")
    if kind == "pdf" and not data.startswith(b"%PDF-"):
        raise Refused(f"{name}: it doesn't start like a PDF.")
    if kind == "zip" and not data.startswith((b"PK\x03\x04", b"PK\x05\x06")):
        raise Refused(f"{name}: it doesn't start like {'an XLSX' if ext == '.xlsx' else 'a ZIP'} file.")
    if kind == "text":
        if b"\x00" in head and not head.startswith((b"\xff\xfe", b"\xfe\xff")):
            raise Refused(f"{name}: it isn't text.")
        if head.startswith((b"PK\x03\x04", b"%PDF-", b"\x1f\x8b", b"Rar!", b"7z\xbc\xaf")):
            raise Refused(f"{name}: it isn't text.")
    return ext


@dataclass
class Saved:
    name: str
    path: str  # relative to the drops root: <case>/<name>
    size: int
    sha256: str
    type: str
    source: str  # "attachment" or "link"
    host: str = ""

    def record(self) -> dict:
        return {"name": self.name, "path": self.path, "size": self.size, "sha256": self.sha256, "type": self.type,
                "source": self.source, "host": self.host}


def save(case_id: str, name: str, data: bytes, source: str, host: str = "") -> Saved:
    """Writes one file into the case's drop folder, checked, read-only, never over another file."""
    name = safe_name(name)
    if len(data) > MAX_FILE_BYTES:
        raise Refused(f"{name}: larger than {MAX_FILE_BYTES // (1024 * 1024)} MB.")
    if not data:
        raise Refused(f"{name}: empty.")
    ext = check_type(name, data)
    folder = case_folder(case_id)
    if shutil.disk_usage(folder).free - len(data) < MIN_FREE_BYTES:
        raise Refused(f"{name}: the disk would be nearly full.")
    digest = hashlib.sha256(data).hexdigest()
    stem = name[: -len(ext)]
    candidate, n = name, 2
    while True:
        target = folder / candidate
        try:
            descriptor = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0), 0o600)
            break
        except FileExistsError:
            with contextlib.suppress(OSError):
                if hashlib.sha256(target.read_bytes()).hexdigest() == digest:  # the same file again: kept once
                    return Saved(candidate, f"{case_id}/{candidate}", len(data), digest, MIME[ext], source, host)
            candidate, n = f"{stem}-{n}{ext}", n + 1
            if n > 99:
                raise Refused(f"{name}: too many files of that name.") from None
    try:
        with os.fdopen(descriptor, "wb") as handle:
            handle.write(data)
        os.chmod(target, 0o400)
    except OSError:
        with contextlib.suppress(OSError):
            target.unlink()
        raise
    return Saved(candidate, f"{case_id}/{candidate}", len(data), digest, MIME[ext], source, host)


# ---- links -------------------------------------------------------------------------------------------------------------

def allowed_hosts(case: dict) -> list[str]:
    """Where a delivery's links may be fetched from: the records portals, and the tracked agency's own domain (never a
    portal's own sender address or a free-mail domain)."""
    hosts = list(foia.PORTALS)
    sender = str(case.get("sender", ""))
    if sender and "@" not in sender and sender not in foia.FREE_MAIL:
        hosts.append(sender)
    return hosts


def links_in(text: str, case: dict) -> tuple[list[str], list[dict]]:
    """(the download links in an email's text that may be fetched, at most MAX_LINKS; the links refused and why). Only
    links on allowed hosts are considered; a sign-in link is refused."""
    hosts = allowed_hosts(case)
    found, refused = [], []
    for match in URL.finditer(text or ""):
        url = match.group(0).rstrip(".,;:!?")
        try:
            target = webread.check_url(url)
        except webread.Refused:
            continue
        if not foia.on_host(target.host, hosts):
            continue
        if LOGIN.search(urllib.parse.unquote(target.path)):
            refused.append({"name": target.host, "why": "a sign-in link: never followed. Fetch it yourself."})
            continue
        if target.url not in found:
            found.append(target.url)
    if len(found) > MAX_LINKS:
        refused.append({"name": f"{len(found) - MAX_LINKS} more links", "why": f"at most {MAX_LINKS} links a delivery."})
    return found[:MAX_LINKS], refused


def _filename(answer: webread.Answer, url: str) -> str:
    disposition = answer.headers.get("content-disposition", "")
    match = re.search(r"filename\*\s*=\s*[^']*'[^']*'([^;]+)", disposition, re.I) or \
        re.search(r'filename\s*=\s*"?([^";]+)"?', disposition, re.I)
    if match:
        return urllib.parse.unquote(match.group(1).strip())
    return urllib.parse.unquote(urllib.parse.urlsplit(url).path.rsplit("/", 1)[-1])


@dataclass
class Download:
    name: str
    data: bytes
    host: str


class Downloader:
    """GETs one delivery link under webread.py's address rules, on allowlisted hosts only. `resolver` and `opener` are
    injectable so tests never touch the network."""

    count_file = "drops_downloads.json"

    def __init__(self, resolver: Callable | None = None, opener: Callable | None = None) -> None:
        self.resolver = resolver
        self.opener = opener

    def _count(self, add: int = 0) -> int:
        path = agora_home() / self.count_file
        today = date.today().isoformat()
        try:
            record = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            record = {}
        count = record.get(today, 0) if isinstance(record, dict) and isinstance(record.get(today), int) else 0
        if add:
            count += add
            write_json(path, {today: count})
        return count

    def get(self, url: str, hosts: list[str]) -> Download:
        """Blocking (runs in a thread). The file behind one link, or Refused."""
        if self._count() >= DAILY_DOWNLOADS:
            raise Refused(f"Today's {DAILY_DOWNLOADS} downloads are used up; more tomorrow.")
        resolver = self.resolver or webread.system_resolver
        opener = self.opener or functools.partial(webread.pinned_get, max_bytes=MAX_FILE_BYTES + 1,
                                                  accept="*/*", agent=USER_AGENT)
        deadline = time.monotonic() + DOWNLOAD_DEADLINE
        current = webread.check_url(url)
        for _ in range(webread.MAX_REDIRECTS + 1):
            if not foia.on_host(current.host, hosts):
                raise Refused(f"the link led to {current.host}, not the agency's site or a records portal.")
            if LOGIN.search(urllib.parse.unquote(current.path)):
                raise Refused(f"the link on {current.host} signs in: never followed. Fetch it yourself.")
            addresses = webread.public_addresses(current, resolver)
            self._count(1)
            answer = opener(current, addresses[0], deadline)
            if answer.status in (301, 302, 303, 307, 308):
                location = answer.headers.get("location", "")
                if not location:
                    raise Refused(f"{current.host} redirected nowhere.")
                current = webread.check_url(urllib.parse.urljoin(current.url, location))
                continue
            if answer.status != 200:
                raise Refused(f"{current.host} answered HTTP {answer.status}.")
            kind = answer.headers.get("content-type", "").split(";")[0].strip().lower()
            if kind in ("text/html", "application/xhtml+xml"):
                raise Refused(f"the link on {current.host} opened a web page (perhaps a sign-in), not a file. "
                              "Fetch it yourself.")
            if kind and kind not in DOWNLOAD_TYPES:
                raise Refused(f"the link on {current.host} sent {kind}, not a records file.")
            if answer.truncated or len(answer.body) > MAX_FILE_BYTES:
                raise Refused(f"the file on {current.host} is larger than {MAX_FILE_BYTES // (1024 * 1024)} MB.")
            if answer.headers.get("content-encoding", "identity").lower().strip() not in ("", "identity"):
                raise Refused(f"{current.host} sent the file compressed in transit, which isn't saved.")
            return Download(_filename(answer, current.url), answer.body, current.host)
        raise Refused("Too many redirects.")


class FakeDownloader:
    """The offline test model's links: answered from memory, nothing leaves the computer."""

    def __init__(self, files: dict[str, tuple[str, bytes]] | None = None) -> None:
        self.files = files or {}
        self.asked: list[str] = []

    def get(self, url: str, hosts: list[str]) -> Download:
        self.asked.append(url)
        target = webread.check_url(url)
        if not foia.on_host(target.host, hosts):
            raise Refused(f"the link led to {target.host}, not the agency's site or a records portal.")
        if url not in self.files:
            raise Refused(f"{target.host} answered HTTP 404.")
        name, data = self.files[url]
        return Download(name, data, target.host)


# ---- the handoff -------------------------------------------------------------------------------------------------------

def handoff(case: dict, delivery: dict, files: list[dict]) -> dict:
    """The handoff record for one saved delivery: purpose `handoff`, anchored to the case's delivery, carrying only the
    declared fields (CARRIES, FILE_FIELDS). Written to AGORA_HOME/handoffs/<id>.json and returned."""
    record_id = "handoff_" + secrets.token_hex(5)
    carries = {"agency": case["agency"], "case_id": case["id"], "reference": case.get("reference", ""),
               "received_at": delivery.get("at", ""),
               "files": [{key: item.get(key) for key in FILE_FIELDS} for item in files]}
    record = {"id": record_id, "purpose": "handoff", "from": foia.MAILMAN, "to": "lab", "route": "post->lab",
              "anchor": {"kind": "foia_delivery", "id": f"{case['id']}/{delivery['uid']}", "case_id": case["id"],
                         "title": f"{case['agency']}: records delivery"},
              "carries": carries, "drop_dir": f"{DROPS}/{LAB}/{case['id']}", "created_at": foia.now(),
              "status": "waiting", "intake": {}, "sample": bool(case.get("sample"))}
    folder = agora_home() / HANDOFFS
    folder.mkdir(parents=True, exist_ok=True)
    write_json(folder / f"{record_id}.json", record)
    return record


def update_handoff(record: dict) -> None:
    write_json(agora_home() / HANDOFFS / f"{record['id']}.json", record)


def handoffs(to: str = "lab") -> list[dict]:
    """Every handoff record to `to`, oldest first (the Lab reads these when it starts)."""
    folder = agora_home() / HANDOFFS
    found = []
    for path in sorted(folder.glob("handoff_*.json")) if folder.is_dir() else []:
        with contextlib.suppress(OSError, ValueError):
            record = json.loads(path.read_text(encoding="utf-8"))
            if isinstance(record, dict) and record.get("to") == to:
                found.append(record)
    return sorted(found, key=lambda record: record.get("created_at", ""))


def deliver_to_lab(record: dict) -> dict:
    """Hands a record to the Project Lab: `lab.intake(record)` when the Lab is built in this server; otherwise the
    record waits in AGORA_HOME/handoffs for the Lab to pick up when it starts. Returns {"state", "detail"}."""
    try:
        from . import lab  # the Project Lab (another branch); absent until it lands
        intake = getattr(lab, "intake")
    except (ImportError, AttributeError):
        return {"state": "waiting", "detail": "The Project Lab isn't built yet; the handoff waits for it."}
    try:
        result = intake(record)
    except Exception as error:  # the Lab's trouble is its own; the files and the record stay
        log.exception("the Lab refused a handoff")
        return {"state": "waiting", "detail": f"The Lab couldn't take it just now ({type(error).__name__})."}
    return {"state": "picked_up", "detail": str(result)[:200] if result else ""}


def find_owner(line: str, link: dict) -> bool:
    """Brings the owner one line through the watches' "come find me" (`presence.find_owner`) when it is built; returns
    whether it took it (else the world shows it at a pause)."""
    try:
        from . import presence  # the watches / "come find me" (another branch); absent until it lands
        finder = getattr(presence, "find_owner")
    except (ImportError, AttributeError):
        return False
    try:
        return bool(finder(source=foia.MAILMAN, text=line, link=link))
    except Exception:
        log.exception("presence.find_owner refused a line")
        return False
