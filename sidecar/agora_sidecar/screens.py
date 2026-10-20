"""Agent screens: the pages the world's agent screens show (DECISIONS 123), made here from records only.

Builder's hall has a screen by its plinth that shows the selected run's change and its preview pictures. The world's
browser draws it in a profile of its own (`agents`, beside the owner's, sharing nothing with it), and that profile may
load only these pages: the browser host refuses anything else (browser/protocol/src/policy.rs). These pages are
documents made from the run's records as runs.py holds them, with nothing the records don't say:

    GET /screen/<key>/none                                    no run to show ("No runs yet")
    GET /screen/<key>/run/<run_id>                            the run: its title and state, its preview pictures
                                                              (the sandboxed before-and-after renders, eyes.py) or
                                                              "No preview yet", and its change as a readable diff
    GET /screen/<key>/lab/<anomalies|flags|foia>              the Project Lab's wall screens (lab_screens.py), from
                                                              the project's own files as the Lab's desk read them
    GET /screen/<key>/charts/<id> | latest?by=<agent>       a chart from its record, or an agent's newest
                                                              (charts.py), and its pictures (<id>.png, .light.png)
    GET /screen/<key>/run/<run_id>/picture/<review|looks>/<name>.jpg
                                                              one of those pictures, only if the run's own
                                                              `pictures` record names it and it is a plain JPEG in
                                                              the run's folder

`key` is made fresh each time the server starts and is sent only to an authenticated world (the `ready` message's
`screens`), so nothing else on this computer can read a run through these pages. The pages carry no script (the agent
profile runs none anyway) and a Content-Security-Policy that lets them load nothing but their own pictures; nothing is
cached. A sample run, or anything from the offline test server, says SAMPLE in chalk on slate (scripts/provenance.gd's
look, DECISIONS 111). Nothing here starts work, reaches a model or changes a record: these are reads.
"""
from __future__ import annotations

import hmac
import html
import json
import re
import secrets
from datetime import datetime
from pathlib import Path
from typing import Callable
from urllib.parse import unquote

from .eyes import _plain_jpeg
from .runs import Runs
from .store import agora_home

RUN_ID = re.compile(r"^run_[a-z0-9]{1,32}$")
PICTURE = re.compile(r"^(review|looks)/[A-Za-z0-9_-]{1,80}\.jpg$")
KEY = re.compile(r"^[A-Za-z0-9_-]{16,64}$")
## The longest diff drawn line by line; the rest is on the Work tab.
MAX_LINES = 3000
MAX_LINE = 400
STATUS_WORDS = {"running": "In progress", "completed": "Finished", "cancelled": "Cancelled",
                "interrupted": "Interrupted", "failed": "Failed"}
MERGE_WORDS = {"merged": "Merged", "rejected": "Turned down", "failed": "Could not be merged"}
HEADERS = {
    "Content-Security-Policy": "default-src 'none'; img-src 'self'; style-src 'unsafe-inline'; base-uri 'none'; "
                               "form-action 'none'; frame-ancestors 'none'",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
    "Cache-Control": "no-store",
    "Cross-Origin-Resource-Policy": "same-origin",
}


class Page:
    """An answer: status, content type and body."""

    def __init__(self, status: int, body: bytes, content_type: str = "text/html; charset=utf-8"):
        self.status = status
        self.body = body
        self.content_type = content_type


class ScreenPages:
    def __init__(self, runs: Runs, live: bool, name_of: Callable[[str], str]):
        self.runs = runs
        self.live = live
        self.name_of = name_of
        self.key = secrets.token_urlsafe(24)
        self.lab = None  # the Project Lab's desk (lab.py), set by the server: its wall screens' pages (lab_screens.py)
        self.activity = None  # chat turns' tool calls (activity.py): the Lab's screens show the Analyst's
        self.charts = None  # charts.Charts, set by the server: the charts' pages and pictures (DECISIONS 203)

    def base(self, port: int) -> str:
        """Where the pages are, for the world (never logged)."""
        return f"http://127.0.0.1:{port}/screen/{self.key}/"

    # ---- routing -------------------------------------------------------------------------

    def answer(self, method: str, path: str) -> Page | None:
        """The page for a request, or None when the request isn't for these pages (the WebSocket handshake goes on)."""
        if not path.startswith("/screen/"):
            return None
        if method != "GET":
            return self.missing()
        parts = path.split("?", 1)[0].split("#", 1)[0].split("/")[2:]
        if not parts or not KEY.match(parts[0]) or not hmac.compare_digest(parts[0], self.key):
            return self.missing()
        rest = parts[1:]
        if rest and rest[0] == "charts" and self.charts is not None:
            query = path.split("?", 1)[1].split("#", 1)[0] if "?" in path else ""
            found = self.charts.page(rest[1:], query, self.live)
            return Page(found[0], found[1], found[2]) if found else self.missing()
        if rest == ["none"]:
            return self.html(self.none_page())
        if len(rest) == 2 and rest[0] == "run" and RUN_ID.match(rest[1]):
            run = self.runs.snapshots.get(rest[1])
            return self.html(self.run_page(run)) if run else self.missing()
        if len(rest) == 5 and rest[0] == "run" and RUN_ID.match(rest[1]) and rest[2] == "picture":
            return self.picture(rest[1], unquote(f"{rest[3]}/{rest[4]}"))
        if len(rest) == 2 and rest[0] == "lab":
            from . import lab_screens
            text = lab_screens.render(rest[1], self.lab, self.lab_reading())
            return self.html(text) if text is not None else self.missing()
        return self.missing()

    def lab_reading(self) -> str:
        """The project file the Lab lead is reading now, from its running run's step or its chat turn's call (the
        records; a page's own address never decides it), if a lab screen shows it."""
        from . import lab_screens
        run = self.runs.active_for("lab")
        found = lab_screens.reading(run.get("lead_detail", "")) if run else ""
        chat = self.activity.of("lab") if self.activity is not None else None
        if not found and chat and chat.get("state") == "tool" and chat.get("tool") == "read_project_file":
            found = lab_screens.reading(chat.get("detail", ""))
        return found

    def html(self, text: str) -> Page:
        return Page(200, text.encode("utf-8"))

    def missing(self) -> Page:
        return Page(404, page("Not found", "", '<p class="calm">There is no such page.</p>', "").encode("utf-8"))

    # ---- what a run says -------------------------------------------------------------------

    def sample(self, run: dict | None) -> str:
        """Why what this shows is demo data ("" when it is real): Provenance.caption()'s words."""
        if not self.live:
            return "offline test server"
        return "scripted sample run" if run is not None and run.get("source") == "sample" else ""

    def none_page(self) -> str:
        body = ('<div class="empty"><h2>No run selected</h2>'
                "<p>The Mason has no runs yet. When the Mason works on something you asked for, its change and its "
                "preview show here.</p></div>")
        return page("No run selected", "The Mason's work", body, self.sample(None))

    def run_page(self, run: dict) -> str:
        lead = self.name_of(str(run.get("contractor_id", "")))
        title = str(run.get("title", "")) or "Untitled run"
        status = str(run.get("status", ""))
        words = [STATUS_WORDS.get(status, status.capitalize() or "Unknown")]
        merge = run.get("merge") or {}
        if merge.get("status") in MERGE_WORDS:
            words.append(MERGE_WORDS[merge["status"]])
        elif run.get("review") and status == "completed":
            words.append("Waiting for your review")
        started = when(run.get("started_at"))
        if started:
            words.append(f"started {started}")
        finished = when(run.get("finished_at"))
        if finished:
            words.append(f"ended {finished}")
        sample = self.sample(run)
        head = (f'<p class="who">{esc(lead)}</p><h1>{esc(title)}</h1>'
                f'<p class="state">{esc(" · ".join(words))}</p>')
        if run.get("source") == "sample":
            head += f'<p class="note">{esc("A scripted sample run: no agent did this work and nothing changed.")}</p>'
        # A landscape screen: the change on the left, its preview beside it.
        body = head + f'<div class="cols"><div class="main">{self.change_section(run)}</div>' \
            f'<aside>{self.preview_section(run)}</aside></div>'

        return page(title, f"{lead} · {title}", body, sample)

    def preview_section(self, run: dict) -> str:
        pairs = pictures_of(run)
        shown = [pair for pair in pairs if pair.get("after")]
        if not shown:
            why = ("Pictures come from the sandboxed render once a change is finished."
                   if run.get("status") == "running" else "This run made no preview pictures.")
            return f'<section class="preview"><h2>Preview</h2><div class="empty small"><h3>No preview yet</h3><p>{esc(why)}</p></div></section>'
        figures = []
        for pair in shown[:4]:
            view = view_title(str(pair.get("view", "")))
            cells = []
            for side, label in (("after", "With the change"), ("before", "Before")):
                relative = str(pair.get(side, ""))
                if PICTURE.match(relative):
                    cells.append(f'<figure><img src="{esc(run["id"])}/picture/{esc(relative)}" alt="{esc(label)}, {esc(view)}">'
                                 f"<figcaption>{esc(label)}</figcaption></figure>")
                else:
                    cells.append(f'<figure class="missing"><div>No picture</div><figcaption>{esc(label)}</figcaption></figure>')
            figures.append(f'<div class="pair"><h3>{esc(view)}</h3><div class="cells">{"".join(cells)}</div></div>')
        note = "Taken in a sandbox from the scene each version of the world would load: pictures, not the live world."
        return f'<section class="preview"><h2>Preview</h2>{"".join(figures)}<p class="note">{esc(note)}</p></section>'

    def change_section(self, run: dict) -> str:
        diff = artifact_of(run, "diff")
        if not diff:
            why = ("The Mason hasn't finished a change in this run yet." if run.get("status") == "running"
                   else "This run ended without a change.")
            return f'<section class="change"><h2>The change</h2><div class="empty small"><h3>No change yet</h3><p>{esc(why)}</p></div></section>'
        review = run.get("review") or {}
        stat = review.get("stat") or {}
        line = ""
        if stat:
            files = len(stat.get("files", []))
            line = (f'<p class="stat">{files} file{"" if files == 1 else "s"} changed · '
                    f'<span class="add">+{int(stat.get("added", 0))}</span> '
                    f'<span class="del">−{int(stat.get("removed", 0))}</span>'
                    f' · commit {esc(str(review.get("sha", ""))[:8])}</p>')
        return f'<section class="change"><h2>{esc(str(diff.get("title") or "The change"))}</h2>{line}{render_diff(str(diff.get("body", "")))}</section>'

    # ---- pictures ------------------------------------------------------------------------------

    def picture(self, run_id: str, relative: str) -> Page:
        run = self.runs.snapshots.get(run_id)
        if not run or not PICTURE.match(relative):
            return self.missing()
        named = {str(pair.get(side, "")) for pair in pictures_of(run) for side in ("before", "after")}
        if relative not in named:
            return self.missing()
        folder = agora_home() / "runs" / run_id
        path = folder / relative
        if not _plain_jpeg(path, path.parent) or Path(path.parent).resolve().parent != folder.resolve():
            return self.missing()
        return Page(200, path.read_bytes(), "image/jpeg")


# ---- pure helpers --------------------------------------------------------------------------------

def esc(text: str) -> str:
    return html.escape(text, quote=True)


def when(stamp: object) -> str:
    """'18:40' today's way: the local time of an ISO stamp, with the day when it isn't today."""
    try:
        moment = datetime.fromisoformat(str(stamp)).astimezone()
    except (TypeError, ValueError):
        return ""
    today = datetime.now().astimezone().date()
    return moment.strftime("%H:%M") if moment.date() == today else moment.strftime("%d %b %H:%M").lstrip("0")


def artifact_of(run: dict, kind: str) -> dict:
    return next((item for item in reversed(run.get("artifacts", [])) if item.get("kind") == kind), {})


def pictures_of(run: dict) -> list[dict]:
    record = artifact_of(run, "pictures")
    if not record:
        return []
    try:
        data = json.loads(str(record.get("body", "")))
    except ValueError:
        return []
    pairs = data.get("pairs", []) if isinstance(data, dict) else []
    return [pair for pair in pairs if isinstance(pair, dict)]


def view_title(view: str) -> str:
    if view.startswith("view:"):
        return f"{view[5:]} viewpoint"
    ends = view.split(">")
    if len(ends) == 2:
        return f"Camera at {ends[0].strip()} looking at {ends[1].split('@')[0].strip()}"
    return view or "A view"


def render_diff(text: str) -> str:
    """A diff as rows: files as headings, hunks as quiet bands, additions and removals tinted; other text as it is."""
    lines = text.splitlines()
    rows = []
    for raw in lines[:MAX_LINES]:
        line = raw if len(raw) <= MAX_LINE else raw[:MAX_LINE] + " …"
        if line.startswith("diff --git a/"):
            name = line[len("diff --git a/"):].split(" b/")[0]
            rows.append(f'<div class="file">{esc(name)}</div>')
        elif line.startswith(("index ", "--- ", "+++ ", "new file mode", "deleted file mode", "similarity index",
                              "rename from", "rename to", "old mode", "new mode")):
            continue
        elif line.startswith("@@"):
            rows.append(f'<div class="hunk">{esc(line)}</div>')
        elif line.startswith("+"):
            rows.append(f'<div class="add">{esc(line)}</div>')
        elif line.startswith("-"):
            rows.append(f'<div class="del">{esc(line)}</div>')
        else:
            rows.append(f'<div class="ctx">{esc(line) or "&nbsp;"}</div>')
    more = len(lines) - MAX_LINES
    if more > 0:
        rows.append(f'<div class="more">{more} more lines: the whole change is on the Mason\'s Work tab.</div>')
    return f'<div class="diff">{"".join(rows)}</div>'


STYLE = """
:root { color-scheme: dark; }
* { box-sizing: border-box; }
html { background: #17191c; color: #e6e2da; min-height: 100%; }
htmlbody { margin: 0; }
body { font: 20px/1.45 "Inter", "Noto Sans", "DejaVu Sans", sans-serif; padding: 40px 56px 64px; }
h1 { font-size: 40px; line-height: 1.15; margin: 0 0 8px; font-weight: 600; letter-spacing: -0.01em; }
h2 { font-size: 22px; margin: 36px 0 12px; font-weight: 600; color: #b9b4aa; text-transform: uppercase; letter-spacing: 0.08em; }
h3 { font-size: 20px; margin: 0 0 8px; font-weight: 600; }
p { margin: 0 0 8px; }
.who { color: #e0a45a; font-size: 20px; margin: 0 0 4px; letter-spacing: 0.02em; }
.state { color: #b9b4aa; font-size: 22px; }
.note { color: #8f8a82; font-size: 17px; margin-top: 10px; }
.calm { color: #b9b4aa; }
.empty { border: 1px solid #2c3035; border-radius: 14px; padding: 48px 56px; margin: 80px auto; max-width: 900px; text-align: center; }
.empty h2 { font-size: 38px; color: #e6e2da; text-transform: none; letter-spacing: 0; margin: 0 0 14px; }
.empty p { color: #a29d94; font-size: 22px; }
.empty.small { margin: 0; padding: 26px 32px; text-align: left; max-width: none; }
.empty.small h3 { font-size: 24px; }
.empty.small p { font-size: 19px; }
.pair { margin: 0 0 22px; }
.pair h3 { color: #b9b4aa; font-weight: 500; font-size: 18px; }
.cells { display: flex; flex-direction: column; gap: 14px; }
.cols { display: grid; grid-template-columns: minmax(0, 1.5fr) minmax(0, 1fr); gap: 40px; align-items: start; margin-top: 8px; }
.cols h2 { margin-top: 22px; }
figure { margin: 0; flex: 1; }
figure img { width: 100%; display: block; border-radius: 10px; background: #0e0f11; }
figure.missing div { aspect-ratio: 16 / 9; display: flex; align-items: center; justify-content: center; border-radius: 10px; border: 1px solid #2c3035; color: #8f8a82; }
figcaption { color: #8f8a82; font-size: 16px; margin-top: 6px; text-align: center; }
.stat { color: #b9b4aa; }
.stat .add { color: #8fc79a; } .stat .del { color: #e09a8f; }
.diff { font: 19px/1.5 "JetBrains Mono", "DejaVu Sans Mono", "Noto Sans Mono", monospace; tab-size: 4; border-radius: 12px; overflow: hidden; border: 1px solid #2c3035; }
.diff div { padding: 0 18px; white-space: pre-wrap; overflow-wrap: anywhere; }
.diff .file { background: #23272c; color: #e6e2da; padding: 10px 18px; font-weight: 600; border-top: 1px solid #2c3035; }
.diff .file:first-child { border-top: 0; }
.diff .hunk { background: #1d2530; color: #8fa9c9; }
.diff .add { background: #19301f; color: #c7ecce; }
.diff .del { background: #3a1f1d; color: #f2cdc7; }
.diff .ctx { color: #cfcac1; }
.diff .more { color: #8f8a82; padding: 12px 18px; }
.sample { background: #22252a; }
.sample-band { font: 600 22px/1 "DejaVu Sans", sans-serif; letter-spacing: 0.3em; color: #e8e6df; opacity: 0.9;
  border: 2px dashed #bdbab2; border-radius: 10px; padding: 12px 18px; margin: 0 0 28px; display: inline-block; }
.sample .who { color: #d8d6cf; }
.sample .diff .add { background: #2b2e2f; color: #e8e6df; }
.sample .diff .del { background: #2b2e2f; color: #bdbab2; text-decoration: line-through; text-decoration-color: #77746e; }
"""


def page(title: str, heading_title: str, body: str, sample: str) -> str:
    """A whole page; `sample` says why it is demo data, chalked across its top ("" for your own records)."""
    band = f'<div class="sample-band">SAMPLE · {esc(sample.upper())}</div>' if sample else ""
    full = f"SAMPLE · {heading_title or title}" if sample else (heading_title or title)
    return (f'<!doctype html><html lang="en" class="{"sample" if sample else "real"}"><head><meta charset="utf-8">'
            f"<title>{esc(full)}</title><style>{STYLE}</style></head>"
            f"<body>{band}{body}</body></html>")
