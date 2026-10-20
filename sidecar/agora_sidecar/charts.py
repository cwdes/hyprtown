"""Charts (DECISIONS 203): agents show data as charts, and every number on one is checked against its source.

The owner's rule from early on: **the model picks the FORM; records fill EVERY VALUE.** An agent holding `chart.make`
(Genesis, the Analyst) calls `make_chart` with a title, a kind and its points, each point naming the
record its number comes from (`ref`). The Agora server then, in code:

- **Checks every ref against the MAKER's own grants** (the same pointer forms the board's `open_ref` reads, and the same
  grants): a page or SEC EDGAR record it read in the last hours (`url:<address>`, web_tools' own cache of what it
  fetched: web.read), a
  file of its project it may read (`file:<path>`, its desk's `read_file` rules: project.read), a board entry it may
  read (`le_…`, `Board.view`), a job's outcome (`jb_…`: its own, or agora.status). A ref it can't read refuses the chart.
- **Looks each number up in that record** (`check`): found, within the source's own rounding or half a percent, in the
  same line, sentence or row as the point's label (or, for a number of three or more significant digits, anywhere in
  it), the point is verified; otherwise it goes in `unverified` and is drawn marked, with a footnote. A timeline's date
  and a network's names are looked up the same way. The model never sends code: drawing is this server's fixed code
  (chart_render.py), one style for every agent.
- **Taint:** a chart built in a turn that read other people's words, or from a record that holds them (the web, the
  project's data, a tainted entry), is `tainted` and drawn marked.
- **The Lab:** a chart by a private lane (consult.PRIVATE_LANES), or from its files or its entries, is `private`.
  Outside the lane (any agent but its maker, the phone) it is only aggregate counts (`outside`), as the board redacts
  the Lab's entries; the owner's own views (the chat, the board page, the world's screens) show it whole.

Records (AGORA_HOME/charts/, never git; the shared contract other parts draw against):

    <id>.json         {id, by, title, subtitle, kind, x_label, y_label, unit, series [{name, points [{x, y, ref,
                       label?}]}], nodes?, edges?, sources [refs], unverified [point paths], why {path: reason}, item,
                       tainted, private, sample, created_at}
    <id>.png          the chart, dark (the chat card, the board, the world's screens, the phone)
    <id>.light.png    the same chart on the light surface (the screens' page in a light scheme)
    <id>.outside.png  a private chart as it may leave its lane: counts only

Pages (screens.py routes them behind its key, for the world's agent screens; no script, no link out):

    GET /screen/<key>/charts/<id>                    the chart, its values in a table, its sources and marks
    GET /screen/<key>/charts/latest?by=<agent>       the newest chart that agent made ("No charts yet" before one)
    GET /screen/<key>/charts/<id>.png | .light.png   the pictures

client -> server   {"type": "chart", "id", "in"}                            the owner's world asks for one, for a place
server -> client   {"type": "chart", "id", "in", "chart" {...record}, "names" {ref: {name, what, item?}}, "png"}
                   (a private chart outside its lane: "chart" is the counts-only view, "png" its outside picture)
                   | {"type": "chart", "id", "in", "missing"}
                   {"type": "charts", "latest" {agent: id}}                 a chart was made (the screens follow it)
"""
from __future__ import annotations

import asyncio
import base64
import html
import json
import logging
import math
import re
import secrets
from datetime import date, datetime, timezone
from pathlib import Path
from typing import Awaitable, Callable

from .store import agora_home, write_json

log = logging.getLogger("agora")

GRANT = "chart.make"
FOLDER = "charts"
KINDS = ("bar", "line", "table", "timeline", "network")
CHART_ID = re.compile(r"^ch_[0-9a-f]{8}$")
TITLE = (3, 90)
SUBTITLE = 160
LABEL = 40
UNIT = 16
MAX_SERIES = 4  # the validated palette's slots (chart_render.SERIES): more series fold into another chart
# Where the world shows an agent's newest chart (/charts/latest?by=<id>; scripts/nordic/interiors/interiors.gd
# chart_screens, DECISIONS 204), so make_chart tells it: an agent told the owner it had no way to (DECISIONS 220).
SCREENS = {"lab": "the board in the Lab (seen only inside the room)"}
MAX_POINTS = {"bar": 24, "line": 60, "table": 20, "timeline": 24}
MAX_NODES = 16
MAX_EDGES = 30
PER_DAY = 40  # charts one agent may make in a day
KEEP = 500
ROUNDING = 0.005  # half a percent: a value rounded for the chart still matches its source
DISTINCT_DIGITS = 3  # a number this precise may be found anywhere in its record, not only beside its label

WEB_READ, PROJECT_READ, STATUS = "web.read", "project.read", "agora.status"
ENTRY_REF = re.compile(r"^le_[0-9a-f]{10}$")
ITEM_REF = re.compile(r"^bi_[0-9a-f]{8}$")
JOB_REF = re.compile(r"^jb_[0-9a-z_]{4,40}$")
ISO_DAY = re.compile(r"^\d{4}-\d{2}-\d{2}$")
_ISO_IN = re.compile(r"\d{4}-\d{2}-\d{2}(?:T[\d:.+Z-]*)?")
_NUMBER = re.compile(
    r"(?<![\w.])(?P<neg>[-−–])?(?P<cur>[$€£])?\s?(?P<num>\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+(?:\.\d+)?)"
    r"(?:\s?(?P<suf>%|percent\b|per cent\b|[KMBT]\b|thousand\b|million\b|billion\b|trillion\b|bn\b|mn\b))?",
    re.I)
_SCALE = {"k": 1e3, "thousand": 1e3, "m": 1e6, "mn": 1e6, "million": 1e6, "b": 1e9, "bn": 1e9, "billion": 1e9,
          "t": 1e12, "trillion": 1e12}
_STOP = {"the", "and", "for", "with", "from", "that", "this", "year", "total", "per", "of", "in"}
_MONTHS = ("january", "february", "march", "april", "may", "june", "july", "august", "september", "october",
           "november", "december")


class ChartError(ValueError):
    """A chart refused, in plain words the model can act on."""


# ---- small helpers ---------------------------------------------------------------------------------------------

def clean(text: object, limit: int) -> str:
    from .board import clean as board_clean, scrub
    return board_clean(scrub(" ".join(str(text or "").split())), limit)


def ref_of(value: object) -> str:
    """A ref as given (a pointer, opened only through Sources.open), without spaces; links are refs here, not words."""
    return "".join(str(value or "").split())[:300]


def now_iso() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds")


def folder() -> Path:
    path = agora_home() / FOLDER
    path.mkdir(parents=True, exist_ok=True)
    return path


def compact(value: float, unit: str = "") -> str:
    """A number as a chart prints it: 1,284 / 12.9K / $4.2M / 45.2%; with a unit in billions, 12.87 is $12.87B."""
    words = (unit or "").strip().lower()
    money = words.startswith("usd") or "$" in words or "dollar" in words
    scale = next((suffix for word, suffix in (("trillion", "T"), ("billion", "B"), ("bn", "B"), ("million", "M"),
                                               ("mn", "M"), ("thousand", "K")) if word in words), "")
    if value == 0:
        return "0"
    if words in ("%", "percent", "per cent", "pct"):
        return f"{value:,.1f}".rstrip("0").rstrip(".") + "%"
    if scale:
        text = f"{value:,.2f}".rstrip("0").rstrip(".") + scale
    else:
        text = ""
        for limit, suffix in ((1e12, "T"), (1e9, "B"), (1e6, "M"), (1e4, "K")):
            if abs(value) >= limit:
                text = f"{value / limit:,.2f}".rstrip("0").rstrip(".") + suffix
                break
        if not text:
            text = f"{value:,.0f}" if value == int(value) else f"{value:,.2f}".rstrip("0").rstrip(".")
    if money:
        return "-$" + text[1:] if text.startswith("-") else "$" + text
    return text


def point_path(series: int, point: int) -> str:
    return f"series[{series}].points[{point}]"


# ---- finding numbers, dates and names in a record ----------------------------------------------------------------

def segments(text: str) -> list[str]:
    """A record's text in the pieces a value and its label must share: lines, then sentences."""
    out = []
    for line in str(text or "").splitlines():
        for part in re.split(r"(?<=[.;!?])\s+(?=[A-Z(\"“])", line):
            if part.strip():
                out.append(part.strip())
    return out


def numbers(text: str) -> list[tuple[float, float, int]]:
    """Every number written in `text` as (value, its own rounding, significant digits), in each form a chart may
    use it: "$1.23B" is 1.23e9 (to 5e6) and 1.23 (to 0.005); "45.2%" is 45.2 and 0.452; 0.452 is also 45.2."""
    text = _ISO_IN.sub(" ", text)  # dates are dates, not numbers
    found = []
    for match in _NUMBER.finditer(text):
        raw = match.group("num")
        try:
            base = float(raw.replace(",", ""))
        except ValueError:
            continue
        digits = len(raw.replace(",", "").replace(".", "").lstrip("0")) or 1
        decimals = len(raw.split(".", 1)[1]) if "." in raw else 0
        half = 0.5 * 10 ** -decimals
        sign = -1.0 if match.group("neg") else 1.0
        suffix = (match.group("suf") or "").lower().strip()
        if suffix in ("%", "percent", "per cent"):
            found += [(sign * base, half, digits), (sign * base / 100, half / 100, digits)]
        elif suffix in _SCALE:
            scale = _SCALE[suffix]
            found += [(sign * base * scale, half * scale, digits), (sign * base, half, digits)]
        else:
            found.append((sign * base, half, digits))
            if decimals and 0 < base <= 1:
                found.append((sign * base * 100, half * 100, digits))
    return found


def matches(value: float, candidate: tuple[float, float, int]) -> bool:
    written, half, _ = candidate
    return abs(value - written) <= half + ROUNDING * abs(written) + 1e-12


def tokens(*labels: str) -> set[str]:
    """What must appear beside a value for it to be the labelled one: a label's words (3+ letters), its years and
    longer numbers, and any date it holds."""
    found: set[str] = set()
    for label in labels:
        low = str(label or "").lower()
        found |= set(re.findall(r"\d{4}-\d{2}-\d{2}", low))
        found |= {w for w in re.findall(r"[a-z][a-z&'-]{2,}", low) if w not in _STOP}
        found |= set(re.findall(r"\d{4,}", low))
    return found


def beside(segment: str, wanted: set[str]) -> bool:
    low = segment.lower()
    return any(re.search(r"(?<![a-z0-9])" + re.escape(token), low) for token in wanted)


def find_value(value: float, text: str, labels: tuple[str, ...]) -> str:
    """"" when `value` is in `text` beside one of `labels` (or precise enough to stand alone), else why not."""
    wanted = tokens(*labels)
    loose = False
    for segment in segments(text):
        for candidate in numbers(segment):
            if not matches(value, candidate):
                continue
            if beside(segment, wanted) or candidate[2] >= DISTINCT_DIGITS:
                return ""
            loose = True
    if loose:
        return "the number is in the source, but not beside its label"
    return "the number isn't in the source"


def date_forms(day: str) -> list[str]:
    """The ways a record may write one day."""
    try:
        when = date.fromisoformat(day)
    except ValueError:
        return [day]
    month = _MONTHS[when.month - 1]
    return [day, f"{month} {when.day}, {when.year}", f"{when.day} {month} {when.year}",
            f"{month[:3]} {when.day}, {when.year}", f"{month[:3]}. {when.day}, {when.year}",
            f"{when.day} {month[:3]} {when.year}"]


def find_date(day: str, text: str) -> str:
    low = " ".join(str(text).lower().split())
    return "" if any(form.lower() in low for form in date_forms(day)) else "the date isn't in the source"


def find_name(name: str, text: str) -> str:
    low = " ".join(str(text).lower().split())
    return "" if " ".join(name.lower().split()) in low else "the name isn't in the source"


# ---- the record a ref points at, read with the maker's own grants -------------------------------------------------

class Record:
    def __init__(self, ref: str, text: str, *, tainted: bool, private: bool = False, what: str = ""):
        self.ref = ref
        self.text = text
        self.tainted = tainted
        self.private = private
        self.what = what


class Sources:
    """Opens a ref for an agent, checked against that agent's own grants (as Board.open_ref is). The desks are the
    server's; any may be None (then refs of that kind can't be opened here)."""

    def __init__(self, charter, *, web=None, desks=None, board=None, jobs=None) -> None:
        self.charter = charter
        self.web = web  # web_tools.WebTools: the pages read in conversation
        self.desks = desks
        self.board = board
        self.jobs = jobs

    def holds(self, contractor, capability: str) -> bool:
        return self.charter.active(contractor, capability) == "allow"

    def need(self, contractor, capability: str, ref: str, what: str) -> None:
        if not self.holds(contractor, capability):
            label = self.charter.capabilities.get(capability, {}).get("label", capability)
            raise ChartError(f"{ref}: {what} you can't read (it needs “{label}”, which you don't hold).")

    def kinds(self, contractor) -> list[str]:
        """What this agent may chart from, in words (the tool's description, the brief and the org manifest)."""
        found = []
        if self.holds(contractor, WEB_READ):
            found.append("pages and SEC EDGAR records it read in the last few hours (url:<the address read_page or "
                         "company_financials showed>)")
        if self.holds(contractor, PROJECT_READ):
            found.append("its project's files it may read, such as the dashboards' aggregates (file:<path>)")
        found.append("board entries it may read (le_…)")
        if self.holds(contractor, STATUS):
            found.append("jobs' outcomes (jb_…)")
        return found

    def open(self, contractor, ref: object) -> Record:
        ref = str(ref or "").strip()
        if re.match(r"^https?://", ref):
            ref = "url:" + ref
        if not ref:
            raise ChartError("Every point needs a ref: the record its number comes from.")
        if ref.startswith("url:"):
            self.need(contractor, WEB_READ, ref, "a web page")
            address = ref[4:].strip()
            if self.web is None:
                raise ChartError(f"{ref}: reading the web isn't in this Hyprtown server.")
            from .webread import normalize
            page = next((p for url, p in self.web.citable().items() if normalize(url) == normalize(address)), None)
            if page is None:
                raise ChartError(f"{ref}: not a page you read in the last few hours. Read it first (read_page, "
                                 "company_financials, company_filings), then chart from it.")
            return Record(ref, f"{page.title}\n{page.text}", tainted=True, what="web")
        if ref.startswith("file:"):
            self.need(contractor, PROJECT_READ, ref, "a project file")
            desk = self.desks.for_contractor(contractor) if hasattr(self.desks, "for_contractor") else self.desks
            if desk is None:
                raise ChartError(f"{ref}: no project desk is in this Hyprtown server.")
            from . import lab as lab_module
            from .board import private_lane
            from .workspace import PolicyError
            path = ref[5:].strip()
            try:
                text = desk.read_file(path)
            except (PolicyError, OSError) as error:
                raise ChartError(f"{ref}: {error}") from None
            return Record(ref, csv_words(text) if path.endswith(".csv") else text,
                          tainted=lab_module.taints("read_project_file", {"path": path}),
                          private=private_lane(contractor.id), what="project")
        if ENTRY_REF.match(ref):
            item, entry = self.board.entry(ref) if self.board is not None else (None, None)
            shown = self.board.view(contractor.id, item, entry) if entry is not None else None
            if shown is None:
                raise ChartError(f"{ref}: not a board entry you can read.")
            counts = "\n".join(f"{c.get('n')} {c.get('what')}" for c in shown.get("counts") or []
                               if isinstance(c, dict))
            from .board import private_lane
            return Record(ref, f"{shown.get('text', '') or shown.get('quoted', '')}\n{counts}",
                          tainted=bool(shown.get("tainted")),
                          private=bool(shown.get("redacted")) or private_lane(entry.get("from")), what="board")
        if JOB_REF.match(ref):
            job = self.jobs.get(ref) if self.jobs is not None else None
            if job is None:
                raise ChartError(f"{ref}: no such job.")
            own = contractor.id in (job.get("agent_id"), job.get("asked_by"))
            if not own and not self.holds(contractor, STATUS):
                raise ChartError(f"{ref}: you can't read that job (you'd need to know how Hyprtown stands).")
            outcome = job.get("outcome") or {}
            counts = "\n".join(f"{c.get('n')} {c.get('what')}" for c in outcome.get("counts") or []
                               if isinstance(c, dict))
            private = bool(job.get("private"))
            words = counts if private and contractor.id != job.get("agent_id") else \
                f"{job.get('title', '')}\n{outcome.get('did', '')}\n{outcome.get('found', '')}\n{counts}"
            return Record(ref, words, tainted=job.get("agent_id") != "builder", private=private, what="job")
        raise ChartError(f"{ref}: not a record a chart can use. Use a page you read (url:…), a project file "
                         "(file:…), a board entry (le_…) or a job (jb_…).")


def csv_words(text: str) -> str:
    """A CSV's rows as lines of "column value" pairs, so a value shares its line with its row's label."""
    import csv
    import io
    try:
        rows = list(csv.reader(io.StringIO(text)))
    except csv.Error:
        return text
    if not rows:
        return ""
    head = rows[0]
    return "\n".join("; ".join(f"{head[i] if i < len(head) else ''} {cell}" for i, cell in enumerate(row))
                     for row in rows[1:])


# ---- the chart record ------------------------------------------------------------------------------------------

def number_of(value: object, where: str) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        try:
            value = float(str(value).replace(",", "").replace("$", "").strip())
        except ValueError:
            raise ChartError(f"{where}: y must be a number.") from None
    if not math.isfinite(float(value)):
        raise ChartError(f"{where}: y must be a finite number.")
    return float(value)


def shape(args: object) -> dict:
    """The model's draft as a chart record (no checks against records yet). Raises ChartError saying what to fix."""
    if not isinstance(args, dict):
        raise ChartError("make_chart takes an object: title, kind, series (or nodes and edges).")
    title = clean(args.get("title"), TITLE[1])
    if len(title) < TITLE[0]:
        raise ChartError(f"title is required: {TITLE[0]}-{TITLE[1]} characters saying what it shows.")
    kind = str(args.get("kind") or "").strip().lower()
    if kind not in KINDS:
        raise ChartError(f"kind must be one of: {', '.join(KINDS)}.")
    chart = {"title": title, "subtitle": clean(args.get("subtitle"), SUBTITLE), "kind": kind,
             "x_label": clean(args.get("x_label"), LABEL), "y_label": clean(args.get("y_label"), LABEL),
             "unit": clean(args.get("unit"), UNIT), "series": [], "nodes": [], "edges": []}
    if kind == "network":
        nodes, edges = args.get("nodes"), args.get("edges")
        if not isinstance(nodes, list) or not 2 <= len(nodes) <= MAX_NODES:
            raise ChartError(f"A network needs 2-{MAX_NODES} nodes, each {{id, label, ref}}.")
        ids = set()
        for n, node in enumerate(nodes):
            if not isinstance(node, dict):
                raise ChartError("Each node is {id, label, ref}.")
            node_id = clean(node.get("id") or node.get("label"), 24)
            label = clean(node.get("label") or node.get("id"), LABEL)
            if not node_id or not label or node_id in ids:
                raise ChartError(f"nodes[{n}]: needs a unique id and a label.")
            ids.add(node_id)
            chart["nodes"].append({"id": node_id, "label": label, "ref": ref_of(node.get("ref"))})
        if not isinstance(edges, list) or len(edges) > MAX_EDGES:
            raise ChartError(f"edges: a list of at most {MAX_EDGES}, each {{from, to, label?, ref}}.")
        for n, edge in enumerate(edges):
            if not isinstance(edge, dict) or edge.get("from") not in ids or edge.get("to") not in ids:
                raise ChartError(f"edges[{n}]: from and to must be node ids.")
            chart["edges"].append({"from": edge["from"], "to": edge["to"], "label": clean(edge.get("label"), 30),
                                   "ref": ref_of(edge.get("ref"))})
        return chart
    series = args.get("series")
    if not isinstance(series, list) or not 1 <= len(series) <= MAX_SERIES:
        raise ChartError(f"series: 1-{MAX_SERIES} series, each {{name, points [{{x, y, ref}}]}}. More than "
                         f"{MAX_SERIES} don't stay readable: make a second chart.")
    total = 0
    for s, one in enumerate(series):
        if not isinstance(one, dict) or not isinstance(one.get("points"), list) or not one["points"]:
            raise ChartError(f"series[{s}]: needs a name and a list of points.")
        if len(one["points"]) > MAX_POINTS[kind]:
            raise ChartError(f"series[{s}]: at most {MAX_POINTS[kind]} points in a {kind} chart.")
        points = []
        for p, point in enumerate(one["points"]):
            where = point_path(s, p)
            if not isinstance(point, dict):
                raise ChartError(f"{where}: each point is {{x, y, ref}}.")
            x = clean(point.get("x"), LABEL)
            if not x:
                raise ChartError(f"{where}: x is required (a label, or an ISO date).")
            if kind == "timeline" and not ISO_DAY.match(x):
                raise ChartError(f"{where}: a timeline's x is a date, YYYY-MM-DD.")
            shown = {"x": x, "ref": ref_of(point.get("ref"))}
            if kind == "timeline":
                shown["label"] = clean(point.get("label"), 60)
                if not shown["label"]:
                    raise ChartError(f"{where}: a timeline's point needs a label (what happened).")
                if point.get("y") not in (None, ""):
                    shown["y"] = number_of(point.get("y"), where)
            else:
                shown["y"] = number_of(point.get("y"), where)
            points.append(shown)
        total += len(points)
        chart["series"].append({"name": clean(one.get("name"), LABEL) or f"Series {s + 1}", "points": points})
    return chart


def check(chart: dict, contractor, sources: Sources) -> tuple[list[str], dict, bool, bool]:
    """Every point against its ref's record, read with the maker's grants: (sources, why each unverified point
    wasn't found {path: reason}, tainted, private). Raises ChartError for a ref the maker can't read."""
    opened: dict[str, Record] = {}

    def record(ref: str) -> Record:
        if ref not in opened:
            opened[ref] = sources.open(contractor, ref)
        return opened[ref]

    why: dict[str, str] = {}
    if chart["kind"] == "network":
        for n, node in enumerate(chart["nodes"]):
            found = record(node["ref"])
            node["ref"] = found.ref
            miss = find_name(node["label"], found.text)
            if miss:
                why[f"nodes[{n}]"] = miss
        labels = {node["id"]: node["label"] for node in chart["nodes"]}
        for n, edge in enumerate(chart["edges"]):
            found = record(edge["ref"])
            edge["ref"] = found.ref
            miss = find_name(labels[edge["from"]], found.text) or find_name(labels[edge["to"]], found.text)
            if miss:
                why[f"edges[{n}]"] = "both names aren't in the source"
    else:
        for s, series in enumerate(chart["series"]):
            for p, point in enumerate(series["points"]):
                found = record(point["ref"])
                point["ref"] = found.ref
                miss = ""
                if chart["kind"] == "timeline":
                    miss = find_date(point["x"], found.text)
                if not miss and "y" in point:
                    miss = find_value(point["y"], found.text, (point["x"], series["name"], point.get("label", "")))
                if miss:
                    why[point_path(s, p)] = miss
    refs = list(dict.fromkeys(r.ref for r in opened.values()))
    return refs, why, any(r.tainted for r in opened.values()), any(r.private for r in opened.values())


# ---- views ---------------------------------------------------------------------------------------------------------

def point_count(chart: dict) -> int:
    if chart.get("kind") == "network":
        return len(chart.get("nodes") or []) + len(chart.get("edges") or [])
    return sum(len(s.get("points") or []) for s in chart.get("series") or [])


def refs_in(chart: dict) -> list[str]:
    """Every ref a shaped chart names, once each, in order."""
    found = [p.get("ref", "") for s in chart.get("series") or [] for p in s.get("points") or []]
    found += [n.get("ref", "") for n in chart.get("nodes") or []] + [e.get("ref", "") for e in chart.get("edges") or []]
    return list(dict.fromkeys(r for r in found if r))


def with_charts(count: int) -> str:
    """" with 2 charts" for an outcome's line (a count: it says nothing a Lab chart holds), "" for none."""
    return f" with {count} chart{'s' if count != 1 else ''}" if count else ""


def outside(chart: dict, name_of: Callable[[str], str] = lambda who: who) -> dict:
    """A private chart as it may leave its lane: aggregate counts, no title, labels, names or refs."""
    unit = str(chart.get("unit") or "").lower()
    shown = {"id": chart["id"], "by": chart.get("by", ""), "kind": chart.get("kind", ""), "private": True,
             "title": f"A chart in {name_of(chart.get('by', ''))}'s lane", "series_count": len(chart.get("series") or []),
             "points": point_count(chart), "unverified_count": len(chart.get("unverified") or []),
             "tainted": bool(chart.get("tainted")), "created_at": chart.get("created_at", ""),
             "sample": bool(chart.get("sample"))}
    if unit in ("count", "counts", "rows", "items", "cases") and chart.get("kind") != "network":
        shown["total"] = sum(p.get("y", 0) for s in chart.get("series") or [] for p in s.get("points") or [])
    return shown


def describe(chart: dict, name_of: Callable[[str], str] = lambda who: who) -> str:
    """One line about a chart, from its record."""
    if chart.get("private") and "series" not in chart:  # an outside view
        total = f", {compact(chart['total'])} in all" if "total" in chart else ""
        return (f"{chart['id']}: {chart['title']} ({chart.get('kind')}, {chart.get('points', 0)} points{total}; its "
                "labels and values stay in the lane).")
    count = point_count(chart)
    missing = len(chart.get("unverified") or [])
    sources = len(chart.get("sources") or [])
    parts = [f"{chart['id']}: {chart.get('kind')} chart “{chart.get('title')}” by {name_of(chart.get('by', ''))}",
             f"{count} value{'s' if count != 1 else ''} from {sources} source{'s' if sources != 1 else ''}"]
    if missing:
        parts.append(f"{missing} not found in {'their sources' if missing != 1 else 'its source'}: drawn marked, "
                     "with a footnote")
    else:
        parts.append("every value found in its source")
    if chart.get("tainted"):
        parts.append("built from other people's words")
    if chart.get("private"):
        parts.append("private to its lane (counts only outside it)")
    return "; ".join(parts) + "."


# ---- the desk ------------------------------------------------------------------------------------------------------

def load(chart_id: object) -> dict | None:
    """A chart's record by its id, or None."""
    if not isinstance(chart_id, str) or not CHART_ID.match(chart_id):
        return None
    try:
        record = json.loads((folder() / f"{chart_id}.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None
    return record if isinstance(record, dict) and record.get("id") == chart_id else None


class Charts:
    def __init__(self, charter, *, web=None, desks=None, board=None, jobs=None, fake: bool = False,
                 broadcast: Callable[[dict], Awaitable[None]] | None = None) -> None:
        self.charter = charter
        self.sources = Sources(charter, web=web, desks=desks, board=board, jobs=jobs)
        self.fake = fake
        self.broadcast = broadcast

    @property
    def board(self):
        return self.sources.board

    def name_of(self, who: str) -> str:
        contractor = self.charter.get(who)
        return contractor.name if contractor is not None else str(who)

    # ---- records ---------------------------------------------------------------------------------------------

    def get(self, chart_id: object) -> dict | None:
        return load(chart_id)

    def all(self) -> list[dict]:
        found = []
        for path in folder().glob("ch_*.json"):
            try:
                record = json.loads(path.read_text(encoding="utf-8"))
            except (OSError, ValueError):
                continue
            if isinstance(record, dict) and CHART_ID.match(str(record.get("id", ""))):
                found.append(record)
        return sorted(found, key=lambda r: (str(r.get("created_at", "")), r["id"]), reverse=True)

    def latest(self, by: str = "") -> dict | None:
        return next((c for c in self.all() if not by or c.get("by") == by), None)

    def made_today(self, by: str) -> int:
        today = date.today().isoformat()
        return sum(1 for c in self.all() if c.get("by") == by and str(c.get("created_at", ""))[:10] >= today)

    def png(self, chart_id: str, variant: str = "") -> Path:
        return folder() / f"{chart_id}{'.' + variant if variant else ''}.png"

    def prune(self) -> None:
        for old in self.all()[KEEP:]:
            for path in folder().glob(f"{old['id']}*"):
                path.unlink(missing_ok=True)

    def view_for(self, reader: str, chart: dict, where: str = "") -> dict:
        """A chart as `reader` may have it: whole for its maker; for the owner's world, `where` naming the place its
        card is shown (the agent whose conversation it is in, or "board"): whole in its maker's own conversation and
        on the board, which the owner reads whole (DECISIONS 201, 203); a private chart anywhere else (another agent's
        conversation, an unnamed place) is counts only, as it is to every other reader and to the phone."""
        if not chart.get("private") or reader == chart.get("by"):
            return chart
        if reader == "owner" and where and where in (chart.get("by"), "board"):
            return chart
        return outside(chart, self.name_of)

    def ref_names(self, chart: dict) -> dict:
        """Each ref of a whole chart in words, for the owner's card: {ref: {name, what, item?}}. A page by its
        address, a board entry by its item (so the card can open it), a job by its title."""
        names: dict[str, dict] = {}
        refs = list(chart.get("sources") or [])
        for series in chart.get("series") or []:
            refs += [p.get("ref", "") for p in series.get("points") or []]
        refs += [n.get("ref", "") for n in chart.get("nodes") or []] + [e.get("ref", "") for e in chart.get("edges") or []]
        for ref in dict.fromkeys(r for r in refs if isinstance(r, str) and r):
            shown = {"name": ref, "what": "Record"}
            try:
                if ref.startswith("url:"):
                    shown = {"name": ref[4:], "what": "Web page"}
                elif ref.startswith("file:"):
                    shown = {"name": ref[5:], "what": "Project file"}
                elif ENTRY_REF.match(ref) and self.board is not None:
                    item, entry = self.board.entry(ref)
                    if item is not None and entry is not None:
                        shown = {"name": f"{self.name_of(entry.get('from', ''))}'s {entry.get('kind', 'entry')} on "
                                         f"“{clean(item.get('title'), 60)}”", "what": "Board entry", "item": item["id"]}
                elif JOB_REF.match(ref) and self.sources.jobs is not None:
                    job = self.sources.jobs.get(ref) or {}
                    shown = {"name": clean(job.get("title") or ref, 80), "what": "Job"}
            except Exception:  # a name is a courtesy: the ref itself still shows
                log.exception("naming %s failed", ref)
            names[ref] = shown
        return names

    # ---- making one -----------------------------------------------------------------------------------------------

    def may(self, contractor) -> str:
        if self.charter.active(contractor, GRANT) != "allow":
            label = self.charter.capabilities.get(GRANT, {}).get("label", GRANT)
            return f"Not permitted: {contractor.name} doesn't hold “{label}” at Do and tell me."
        return ""

    async def make(self, contractor, args: object, turn: dict | None = None,
                   only: Callable[[str], str] | None = None) -> tuple[str, bool]:
        """make_chart: (the chart's id and one line about it, is_error). The chart is checked, kept and drawn here.
        `only`: a job step's own rule for which refs it may chart from ("" when a ref may be used, else why not), on
        top of the maker's grants (a Lab outcome charts only from its run's write-ups and the dashboards). A chart
        made in a `turn` is added to its `charts` list (the job's outcome and the board entry list them)."""
        refused = self.may(contractor)
        if refused:
            return refused, True
        if self.made_today(contractor.id) >= PER_DAY:
            return f"Not made: {PER_DAY} charts already today.", True
        try:
            chart = shape(args)
            if only is not None:
                for ref in refs_in(chart):
                    why_not = only(ref)
                    if why_not:
                        raise ChartError(f"{ref}: {why_not}")
            sources, why, tainted, private = check(chart, contractor, self.sources)
        except ChartError as error:
            return f"Not made: {error}", True
        from .board import private_lane
        turn = turn if turn is not None else {}
        chart.update(id="ch_" + secrets.token_hex(4), by=contractor.id, sources=sources, unverified=list(why),
                     why=why, item="", tainted=tainted or bool(turn.get("mail_read")),
                     private=private or private_lane(contractor.id), sample=self.fake, created_at=now_iso())
        if chart["kind"] != "network":
            chart.pop("nodes", None)
            chart.pop("edges", None)
        item = str((args or {}).get("item") or turn.get("item") or "") if isinstance(args, dict) else ""
        attached = ""
        if item and ITEM_REF.match(item) and self.board is not None:
            attached = self.attach(chart, contractor, item, turn)
        write_json(folder() / f"{chart['id']}.json", chart)
        try:
            from . import chart_render
            await asyncio.to_thread(chart_render.render_all, chart, folder(), self.name_of)
        except Exception as error:  # the record stays; the picture says it couldn't be drawn
            log.exception("drawing %s failed", chart["id"])
            return f"Not drawn: {error}", True
        self.prune()
        turn.setdefault("charts", []).append(chart["id"])
        if self.broadcast is not None:
            await self.broadcast({"type": "charts", "latest": self.latest_by()})
        line = describe(chart, self.name_of)
        if why:
            line += " Not found: " + "; ".join(f"{path} ({reason})" for path, reason in list(why.items())[:6]) + "."
        return line + attached + " The chart shows in this chat; say what it shows in a sentence.", False

    def attach(self, chart: dict, contractor, item_id: str, turn: dict) -> str:
        """The chart as a finding on the board item this turn works on (its id and sources as refs)."""
        from .board import BoardError
        try:
            entry = self.board.append(item_id, contractor.id, "finding", f"Chart: {chart['title']}",
                                      refs=[chart["id"], *chart["sources"]][:12], tainted=chart["tainted"],
                                      contributors=turn.get("contributors") or ())
        except BoardError as error:
            return f" Not attached to {item_id}: {error}"
        chart["item"] = item_id
        return f" Attached to board item {item_id} ({entry['id']})."

    def latest_by(self) -> dict:
        found: dict[str, str] = {}
        for chart in self.all():
            found.setdefault(str(chart.get("by", "")), chart["id"])
        return found

    def snapshot(self) -> dict:
        return {"type": "charts", "latest": self.latest_by()}

    # ---- the owner's world asks for one ----------------------------------------------------------------------------

    def reply(self, message: dict) -> dict:
        """A chart for the owner's world, as it may be shown where its card is (`in`: the agent whose conversation
        it is in, or "board"; view_for): whole, with its refs in words (`names`) and its dark picture, which the
        card draws from when it can't draw the kind itself; or, a private chart outside its lane, counts only with
        the counts-only picture. `in` is echoed so the world keeps each place's view apart."""
        chart_id = str(message.get("id", ""))
        where = str(message.get("in", ""))[:40]
        chart = self.get(chart_id)
        path = self.png(chart_id)
        if chart is None or not path.is_file():
            return {"type": "chart", "id": chart_id, "in": where, "missing": True}
        shown = self.view_for("owner", chart, where)
        if shown is not chart:
            picture = self.png(chart_id, "outside")
            return {"type": "chart", "id": chart_id, "in": where, "chart": shown,
                    "png": base64.b64encode(picture.read_bytes()).decode("ascii") if picture.is_file() else ""}
        return {"type": "chart", "id": chart_id, "in": where, "chart": chart, "names": self.ref_names(chart),
                "png": base64.b64encode(path.read_bytes()).decode("ascii")}

    # ---- the world's screens -----------------------------------------------------------------------------------------

    def page(self, rest: list[str], query: str, live: bool) -> tuple[int, bytes, str] | None:
        """/screen/<key>/charts/<rest>: (status, body, content type), or None for not found."""
        if len(rest) != 1:
            return None
        name = rest[0]
        picture = re.match(r"^(ch_[0-9a-f]{8})(?:\.(light))?\.png$", name)
        if picture:
            path = self.png(picture.group(1), picture.group(2) or "")
            if self.get(picture.group(1)) is None or not path.is_file():
                return None
            return 200, path.read_bytes(), "image/png"
        # `view=wall`: a wall screen's page in a room (DECISIONS 204): the dark picture alone, fitted to the glass.
        wall = "view=wall" in query.split("&")
        if name == "latest":
            by = ""
            for part in query.split("&"):
                key, _, value = part.partition("=")
                if key == "by" and re.match(r"^[a-z0-9_-]{1,40}$", value):
                    by = value
            chart = self.latest(by)
            body = chart_page(chart, self.name_of, live, wall) if chart else empty_page(self.name_of(by) if by else "", live, wall)
            return 200, body.encode("utf-8"), "text/html; charset=utf-8"
        chart = self.get(name)
        if chart is None:
            return None
        return 200, chart_page(chart, self.name_of, live, wall).encode("utf-8"), "text/html; charset=utf-8"


# ---- the screens' page: from the record, no script ----------------------------------------------------------------

STYLE = """
:root { color-scheme: dark; --surface: #1d1c1a; --plane: #121110; --ink: #f0ece4; --secondary: #c3bdb0;
  --muted: #8f897d; --hair: #2e2c29; --warn: #e0a45a; }
@media (prefers-color-scheme: light) { :root { color-scheme: light; --surface: #f7f4ee; --plane: #ece8e0;
  --ink: #1b1a18; --secondary: #55514a; --muted: #77726a; --hair: #e4dfd5; --warn: #8a5a00; } }
html { background: var(--plane); color: var(--ink); }
body { margin: 0; padding: 24px 32px; font: 16px/1.45 system-ui, -apple-system, "Segoe UI", sans-serif; }
.sample { background: #2a2b2e; color: #f3efe2; letter-spacing: .3em; text-align: center; padding: 6px;
  border: 2px dashed #8a8778; margin-bottom: 16px; font-weight: 600; }
figure { margin: 0; background: var(--surface); border-radius: 12px; padding: 8px; }
figure img { width: 100%; height: auto; display: block; }
.marks { display: flex; gap: 10px; flex-wrap: wrap; margin: 12px 0; }
.mark { border: 1px solid var(--hair); border-radius: 999px; padding: 2px 12px; color: var(--secondary); }
.mark.warn { color: var(--warn); border-color: var(--warn); }
table { border-collapse: collapse; width: 100%; margin-top: 12px; font-variant-numeric: tabular-nums; }
th, td { text-align: left; padding: 6px 10px; border-bottom: 1px solid var(--hair); }
th { color: var(--muted); font-weight: 500; }
td.n { text-align: right; } .miss { color: var(--warn); }
.calm { color: var(--secondary); } code { color: var(--secondary); }
h1 { font-size: 22px; margin: 0 0 4px; } .sub { color: var(--secondary); margin: 0 0 12px; }
"""


def esc(text: object) -> str:
    return html.escape(str(text), quote=True)


# A wall screen's page (`view=wall`, DECISIONS 204): dark whatever the browser prefers (a lit page would outshine the
# room's lamps), the picture (which carries its title, marks and sources) as large as the glass allows, no scroll.
WALL_STYLE = """
:root, :root:not(.x) { color-scheme: dark; --surface: #1d1c1a; --plane: #1d1c1a; --ink: #f0ece4; --secondary: #c3bdb0;
  --muted: #8f897d; --hair: #2e2c29; --warn: #e0a45a; }
html, body { height: 100%; overflow: hidden; }
body { box-sizing: border-box; padding: 18px 28px; display: flex; flex-direction: column; }
figure { flex: 1; min-height: 0; padding: 0; display: flex; align-items: center; justify-content: center; }
figure img { width: 100%; height: 100%; object-fit: contain; }
.empty { margin: auto; text-align: center; } .empty h1 { font-size: 44px; margin-bottom: 12px; }
.empty p { font-size: 22px; }
"""


def _frame(title: str, body: str, live: bool, sample: bool, wall: bool = False) -> str:
    band = '<div class="sample">SAMPLE · offline test server</div>' if (sample or not live) else ""
    style = STYLE + WALL_STYLE if wall else STYLE
    return (f'<!doctype html><html lang="en"><head><meta charset="utf-8"><title>{esc(title)}</title>'
            f"<style>{style}</style></head><body>{band}{body}</body></html>")


def empty_page(who: str, live: bool, wall: bool = False) -> str:
    words = f"{who} hasn't made a chart yet." if who else "No charts yet."
    body = (f'<h1>No charts yet</h1><p class="calm">{esc(words)} A chart shows here when an agent makes one from its '
            "records.</p>")
    return _frame("No charts yet", f'<div class="empty">{body}</div>' if wall else body, live, False, wall)


def chart_page(chart: dict, name_of: Callable[[str], str], live: bool, wall: bool = False) -> str:
    """The chart for a world's screen: the pictures (light and dark), its marks, every value with its ref and whether
    it was found, and its sources. Nothing here but the record. On a wall (`wall`): the dark picture alone, which draws
    the title, the marks and the sources itself."""
    if wall:
        return _frame(chart.get("title", "Chart"), f'<figure><img src="{esc(chart["id"])}.png" '
                      f'alt="{esc(chart.get("title", ""))}"></figure>', live, bool(chart.get("sample")), True)
    marks = []
    missing = chart.get("unverified") or []
    if missing:
        marks.append(f'<span class="mark warn">† {len(missing)} value{"s" if len(missing) != 1 else ""} not found in '
                     "the source</span>")
    else:
        marks.append('<span class="mark">Every value found in its source</span>')
    if chart.get("tainted"):
        marks.append('<span class="mark">Built from other people\'s words</span>')
    if chart.get("private"):
        marks.append('<span class="mark">Private to its lane</span>')
    rows = []
    why = chart.get("why") or {}
    if chart.get("kind") == "network":
        for n, node in enumerate(chart.get("nodes") or []):
            miss = why.get(f"nodes[{n}]", "")
            rows.append(f"<tr><td>{esc(node['label'])}</td><td></td><td><code>{esc(node['ref'])}</code></td>"
                        f'<td class="{"miss" if miss else ""}">{esc("† " + miss if miss else "found")}</td></tr>')
        head = "<tr><th>Name</th><th></th><th>Source</th><th>Checked</th></tr>"
    else:
        for s, series in enumerate(chart.get("series") or []):
            for p, point in enumerate(series.get("points") or []):
                miss = why.get(point_path(s, p), "")
                value = compact(point["y"], chart.get("unit", "")) if "y" in point else ""
                label = point["x"] + (f" — {point['label']}" if point.get("label") else "")
                rows.append(f"<tr><td>{esc(series['name'])}</td><td>{esc(label)}</td><td class=\"n\">{esc(value)}"
                            f"</td><td><code>{esc(point['ref'])}</code></td>"
                            f'<td class="{"miss" if miss else ""}">{esc("† " + miss if miss else "found")}</td></tr>')
        head = "<tr><th>Series</th><th>Point</th><th>Value</th><th>Source</th><th>Checked</th></tr>"
    picture = (f'<figure><picture><source srcset="{esc(chart["id"])}.light.png" media="(prefers-color-scheme: light)">'
               f'<img src="{esc(chart["id"])}.png" alt="{esc(chart.get("title", ""))}"></picture></figure>')
    who = name_of(chart.get("by", ""))
    body = (f"<h1>{esc(chart.get('title', ''))}</h1><p class=\"sub\">{esc(chart.get('subtitle') or '')} "
            f"<span class=\"calm\">· by {esc(who)}, {esc(str(chart.get('created_at', ''))[:10])}</span></p>"
            f"{picture}<div class=\"marks\">{''.join(marks)}</div><table>{head}{''.join(rows)}</table>")
    return _frame(chart.get("title", "Chart"), body, live, bool(chart.get("sample")))


# ---- the tool --------------------------------------------------------------------------------------------------------

def tool(contractor, charter, sources: Sources | None = None) -> dict | None:
    """make_chart, for an agent holding chart.make at Do and tell me; its description says what it may chart from."""
    if charter.active(contractor, GRANT) != "allow":
        return None
    kinds = (sources or Sources(charter)).kinds(contractor)
    point = {"type": "object", "properties": {
        "x": {"type": "string", "description": "The label (a year, a name) or an ISO date (line, timeline)."},
        "y": {"type": "number", "description": "The value, exactly as the record has it (rounded at most a little)."},
        "ref": {"type": "string", "description": "The record the value is in."},
        "label": {"type": "string", "description": "timeline only: what happened that day."}},
        "required": ["x", "ref"]}
    return {
        "name": "make_chart",
        "description": (
            "Show data as a chart in the chat (and on the board item you work on). You choose the form and the points; "
            "every point names the record its value comes from (ref), and the Hyprtown server looks each value up in that "
            "record: one it can't find is drawn marked with a footnote, so copy values from the record, never "
            "estimate. Kinds: bar (compare categories), line (change over time), table (exact values), timeline "
            "(dated events: x a date, label what happened), network (who connects to whom: nodes and edges). At most "
            f"{MAX_SERIES} series. You may chart from: " + "; ".join(kinds) + ". Returns the chart's id and a line "
            "about it; tell the owner in a sentence what it shows."
            + (f" Your newest chart also shows on {SCREENS[contractor.id]} in the world, so making a chart is how you "
               "update that screen (it shows one chart: the newest)." if contractor.id in SCREENS else "")),
        "eager_input_streaming": True,
        "input_schema": {"type": "object", "properties": {
            "title": {"type": "string", "description": "What it shows, under 90 characters."},
            "subtitle": {"type": "string", "description": "Optional: the unit, period or source in a few words."},
            "kind": {"type": "string", "enum": list(KINDS)},
            "x_label": {"type": "string"}, "y_label": {"type": "string"},
            "unit": {"type": "string", "description": "USD, %, count, or a short unit."},
            "series": {"type": "array", "items": {"type": "object", "properties": {
                "name": {"type": "string"}, "points": {"type": "array", "items": point}},
                "required": ["name", "points"]}},
            "nodes": {"type": "array", "description": "network only", "items": {"type": "object", "properties": {
                "id": {"type": "string"}, "label": {"type": "string"}, "ref": {"type": "string"}},
                "required": ["id", "label", "ref"]}},
            "edges": {"type": "array", "description": "network only", "items": {"type": "object", "properties": {
                "from": {"type": "string"}, "to": {"type": "string"}, "label": {"type": "string"},
                "ref": {"type": "string"}}, "required": ["from", "to", "ref"]}},
            "item": {"type": "string", "description": "Optional: the board item (bi_…) it belongs to."}},
            "required": ["title", "kind"]},
    }


def brief(contractor, charter) -> str:
    """The capability brief's line, from the same list the tool's description uses."""
    return ("Use make_chart when numbers are clearer as a picture (a comparison, a trend, dated events, who connects "
            "to whom). Copy each value from its record and name that record as the point's ref; the Hyprtown server "
            "checks every value and marks any it can't find. You may chart from: "
            + "; ".join(Sources(charter).kinds(contractor)) + ".")


# ---- charts in the work agents do (a job's outcome, a woken board turn) -------------------------------------------

# When a chart helps, for the jobs' briefs and their chart steps (DECISIONS 206). Agents choose; most outcomes need none.
WHEN = ("A chart helps when numbers change over time, compare several things, or spread across a range; never as "
        "decoration, and not for one or two numbers. Give every point the ref of the record its value is copied from.")
STEP_ROUNDS = 3  # model calls in a job's chart step
STEP_CHARTS = 3  # charts one step may make


async def step(charts: "Charts | None", agent, contractor, *, model: str, system: str, prompt: str, turn: dict,
               only: Callable[[str], str] | None = None, offline: str = "") -> float:
    """A job's chart step: a few calls on the agent's model with make_chart as its only tool, from the material in
    `prompt`. Each chart is checked exactly as make_chart's always are (Charts.make: the maker's grants, every value,
    taint, the private lanes), plus `only`; the charts made land in turn["charts"]. Returns what the calls cost (the
    caller records it). Nothing here when the agent doesn't hold chart.make at Do and tell me."""
    if charts is None or agent is None or contractor is None:
        return 0.0
    offered = tool(contractor, charts.charter, charts.sources)
    if offered is None:
        return 0.0
    messages: list[dict] = [{"role": "user", "content": prompt}]
    used = 0.0
    for call in range(STEP_ROUNDS):
        reply = await agent.complete(model=model, system=system, messages=list(messages), tools=[offered],
                                     tool_choice={"type": "none"} if call == STEP_ROUNDS - 1 else None,
                                     max_tokens=6000, effort="low", offline=offline)
        used += float(reply.get("usd") or 0.0)
        uses = reply.get("tool_uses") or []
        if reply.get("stop_reason") != "tool_use" or not uses:
            break
        messages.append({"role": "assistant", "content": reply.get("content", [])})
        results = []
        for use in uses:
            if use.get("name") != "make_chart":
                text, is_error = "Only make_chart is offered here.", True
            elif len(turn.get("charts") or []) >= STEP_CHARTS:
                text, is_error = f"Not made: at most {STEP_CHARTS} charts for one outcome.", True
            else:
                args = dict(use.get("input") or {}) if isinstance(use.get("input"), dict) else use.get("input")
                if isinstance(args, dict):
                    args.pop("item", None)  # a step's chart goes on its own job's item (the turn's), never another
                text, is_error = await charts.make(contractor, args, turn, only=only)
            results.append({"type": "tool_result", "tool_use_id": use.get("id", ""), "content": text,
                            "is_error": is_error})
        messages.append({"role": "user", "content": results})
    return round(used, 6)


def summary(chart_id: str, reader: str = "owner", name_of: Callable[[str], str] = lambda who: who) -> str:
    """One line about a chart for a reader (the grader, Genesis' read_out): its kind, title, values, sources and how
    many weren't found; a Lab chart as counts only to anyone but the owner and its maker."""
    chart = load(chart_id)
    if chart is None:
        return f"{chart_id}: no such chart."
    if chart.get("private") and reader not in ("owner", chart.get("by")):
        return describe(outside(chart, name_of), name_of)
    line = describe(chart, name_of)
    sources = ", ".join((chart.get("sources") or [])[:6])
    return line + (f" Sources: {sources}." if sources else "")
