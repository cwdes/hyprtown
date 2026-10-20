"""The Project Lab's screens (DECISIONS 148): pages the lab's wall screens show in the world browser's `agents` profile,
made only from the project's own files as the Lab's desk (lab.py) read them. Served by screens.py behind the same key:

    GET /screen/<key>/lab/anomalies     the headline figures, a distribution with one series against the rest, the
                                        weekly timeline, where the flags cluster
    GET /screen/<key>/lab/flags         counts by check (each check's share of rows flagged and the known problems it
                                        caught), the share flagged by group and period, duplicates and bursts
    GET /screen/<key>/lab/foia          the records-request tracker and what the Mailman handed over

No script (the profile runs none), charts as inline SVG with a <title> on each mark, a table beside every chart, and
"No data yet" with the file it would come from wherever the project has none. The offline test server's sample says
SAMPLE in chalk across the top, as every agent screen does.
"""
from __future__ import annotations

import html
from datetime import date

from . import lab as lab_module

# Dark chart surface and the categorical slots validated against it (dataviz validator: all checks pass).
SERIES = ("#3987e5", "#d95926", "#199e70")
MUTED = "#5f5d57"
ACCENT = "#d95926"


def esc(text: object) -> str:
    return html.escape(str(text), quote=True)


def figure(value: str, metric: str) -> str:
    """A headline value as the project wrote it, made readable: shares as percents, dollars with commas. The number is
    the file's; only its printing changes."""
    number = lab_module.number(value)
    if number is None:
        return value
    words = metric.lower()
    if 0 <= number <= 1 and any(w in words for w in ("share", "rate")):
        return f"{number * 100:.1f}%"
    if "dollar" in words:
        return f"${number:,.0f}"
    return f"{number:,.0f}" if number == int(number) else f"{number:,.2f}"


def none_yet(what: str, source: str) -> str:
    return (f'<div class="empty small"><h3>No data yet</h3><p>{esc(what)} comes from <code>{esc(source)}</code> in '
            "the project, which isn't there. Its scripts write it (scripts/export_dashboard.py).</p></div>")


def bars(points: list[tuple[str, float, str]], width: int = 1160, height: int = 300, label_every: int = 1,
         fmt=lambda v: f"{v:,.0f}", unit: str = "rows") -> str:
    """Vertical bars from a zero baseline: (label, value, colour). A <title> on each bar says its value."""
    if not points:
        return ""
    top = max(v for _, v, _ in points) or 1.0
    left, bottom, gap = 64, 40, 2
    inner = width - left - 40  # room for the last label
    step = inner / len(points)
    marks, labels = [], []
    for tick in range(0, 5):
        value = top * tick / 4
        y = height - bottom - (height - bottom - 16) * tick / 4
        marks.append(f'<line x1="{left}" x2="{left + inner}" y1="{y:.1f}" y2="{y:.1f}" class="grid"/>'
                     f'<text x="{left - 10}" y="{y + 6:.1f}" class="axis" text-anchor="end">{esc(fmt(value))}</text>')
    for index, (label, value, colour) in enumerate(points):
        h = (height - bottom - 16) * value / top
        x = left + index * step + gap / 2
        w = max(step - gap, 1.0)
        y = height - bottom - h
        marks.append(f'<rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{max(h, 0):.1f}" rx="{min(4, w / 2):.1f}" '
                     f'fill="{colour}"><title>{esc(label)}: {esc(fmt(value))} {esc(unit)}</title></rect>')
        if index % label_every == 0:
            labels.append(f'<text x="{x + w / 2:.1f}" y="{height - 12}" class="axis" text-anchor="middle">'
                          f'{esc(label)}</text>')
    return (f'<svg viewBox="0 0 {width} {height}" class="chart" role="img">{"".join(marks)}'
            f'<line x1="{left}" x2="{left + inner}" y1="{height - bottom}" y2="{height - bottom}" class="base"/>'
            f'{"".join(labels)}</svg>')


def hbars(rows: list[tuple[str, float, str, str]], width: int = 1160, fmt=lambda v: f"{v * 100:.1f}%") -> str:
    """Horizontal bars: (label, value, colour, note shown at the bar's end)."""
    if not rows:
        return ""
    top = max(v for _, v, _, _ in rows) or 1.0
    left, row, pad = min(560, max(200, 10 * max(len(label) for label, *_ in rows) + 24)), 46, 10
    height = row * len(rows) + pad
    inner = width - left - 260
    marks = []
    for index, (label, value, colour, note) in enumerate(rows):
        y = pad + index * row
        w = max(inner * value / top, 2.0)
        marks.append(f'<text x="{left - 14}" y="{y + 27}" class="label" text-anchor="end">{esc(label)}</text>'
                     f'<rect x="{left}" y="{y + 8}" width="{w:.1f}" height="{row - 18}" rx="4" fill="{colour}">'
                     f'<title>{esc(label)}: {esc(fmt(value))}</title></rect>'
                     f'<text x="{left + w + 12:.1f}" y="{y + 27}" class="value">{esc(fmt(value))}'
                     f'<tspan class="note">{esc("  " + note if note else "")}</tspan></text>')
    return f'<svg viewBox="0 0 {width} {height}" class="chart" role="img">{"".join(marks)}</svg>'


def table(rows: list[dict], columns: list[tuple[str, str]], limit: int = 10) -> str:
    head = "".join(f"<th>{esc(title)}</th>" for _, title in columns)
    body = "".join("<tr>" + "".join(f"<td>{esc(row.get(key, ''))}</td>" for key, _ in columns) + "</tr>"
                   for row in rows[:limit])
    return f'<table><thead><tr>{head}</tr></thead><tbody>{body}</tbody></table>'


def compact(value: float) -> str:
    """A bin's value as a short axis label: 25.4, 1.2k, 3M."""
    size = abs(value)
    if size >= 1_000_000:
        return f"{value / 1_000_000:g}M"
    if size >= 10_000:
        return f"{value / 1000:g}k"
    return f"{value:g}"


def anomalies(data: dict) -> str:
    dash = data.get("dashboards", {})
    parts = []
    headline = dash.get("headline")
    if headline:
        tiles = "".join(f'<div class="tile"><div class="big">{esc(figure(h["value"], h["metric"]))}</div>'
                        f'<div class="what">{esc(h["metric"])}</div></div>' for h in headline[:8])
        parts.append(f'<section><h2>The headline</h2><div class="tiles">{tiles}</div>'
                     f'<p class="src">outputs/dashboard/headline.csv</p></section>')
    else:
        parts.append(f"<section><h2>The headline</h2>{none_yet('The headline', 'outputs/dashboard/headline.csv')}</section>")
    hist = dash.get("hist")
    if hist:
        highlighted = [b for b in hist if b["highlight"]]
        rest = next((b["series"] for b in hist if not b["highlight"]), "")
        points = [(compact(b["bin"]), b["rows"], ACCENT if b["highlight"] else MUTED) for b in hist]
        every = max(1, len(points) // 10)
        legend = ""
        if highlighted:
            legend = (f'<p class="legend"><span class="key" style="background:{ACCENT}"></span>'
                      f'{esc(highlighted[0]["series"])} · <span class="key" style="background:{MUTED}"></span>'
                      f"{esc(rest)}</p>")
        step = hist[1]["bin"] - hist[0]["bin"] if len(hist) > 1 else 0
        parts.append(f"<section><h2>Distribution: one series against the rest</h2>{legend}"
                     f"{bars(points, label_every=every)}<p class=\"src\">outputs/dashboard/value_hist.csv · each bar a "
                     f"{step:g} bin</p></section>")
    else:
        parts.append(f"<section><h2>Distribution</h2>{none_yet('The distribution', 'outputs/dashboard/value_hist.csv')}</section>")
    weekly = dash.get("weekly")
    if weekly:
        points = [(w["week"][5:], w["rows"], SERIES[0]) for w in weekly]
        parts.append(f"<section><h2>Timeline: flagged rows by week</h2>{bars(points, height=240)}"
                     f'<p class="src">outputs/dashboard/weekly.csv</p></section>')
    else:
        parts.append(f"<section><h2>Timeline</h2>{none_yet('The weekly timeline', 'outputs/dashboard/weekly.csv')}</section>")
    top = dash.get("top")
    if top:
        columns = [(key, key.replace("_", " ")) for key in top[0].keys()]
        parts.append(f"<section><h2>Where the flags cluster</h2>{table(top, columns, 6)}"
                     f'<p class="src">outputs/dashboard/top_groups.csv</p></section>')
    return "".join(parts)


def flags(data: dict) -> str:
    dash = data.get("dashboards", {})
    parts = []
    rows = dash.get("flags")
    if rows:
        shown = [(r["check"], r["rate"] or 0.0, SERIES[0], f"caught {r['confirmed']} of {r['known']} known problems")
                 for r in rows if r.get("rate") is not None]
        parts.append("<section><h2>Counts by check: share of rows each check flags</h2>"
                     f"{hbars(shown)}<p class=\"src\">outputs/dashboard/checks.csv · the known problems are the ones "
                     "the project has already confirmed; a flag is not a finding</p></section>")
        parts.append(table(rows, [("check", "Check"), ("what", "What it flags"), ("confirmed", "Known caught"),
                                  ("known", "Of")], 14))
    else:
        parts.append(f"<section><h2>Counts by check</h2>{none_yet('The checks', 'outputs/dashboard/checks.csv')}</section>")
    groups = dash.get("groups")
    if groups:
        periods = list(dict.fromkeys(r["period"] for r in groups))[:3]
        colour = {period: SERIES[i] for i, period in enumerate(periods)}
        rows_out = [(f"{r['group']} · {r['period']}", r["share"] or 0.0, colour.get(r["period"], MUTED),
                     f"{r['rows']:,} rows") for r in groups if r["period"] in colour]
        legend = " · ".join(f'<span class="key" style="background:{colour[p]}"></span>{esc(p)}' for p in periods)
        parts.append(f"<section><h2>By group and period: share of rows flagged</h2><p class=\"legend\">{legend}</p>"
                     f"{hbars(rows_out)}<p class=\"src\">outputs/dashboard/group_period.csv</p></section>")
    for key, title, source in (("duplicates", "Duplicates", "duplicates.csv"), ("bursts", "Bursts", "bursts.csv")):
        found = dash.get(key)
        if found:
            columns = [(k, k.replace("_", " ")) for k in found[0].keys()]
            parts.append(f"<section><h2>{title}</h2>{table(found, columns, 6)}<p class=\"src\">outputs/dashboard/"
                         f"{source}</p></section>")
    return "".join(parts)


def foia(data: dict) -> str:
    tracker = data.get("foia", {})
    if not tracker.get("found"):
        return f"<section><h2>Records requests</h2>{none_yet('The tracker', lab_module.TRACKER)}</section>"
    today = date.today().isoformat()
    rows = []
    for item in tracker.get("items", []):
        state = item.get("state", "")
        tone = {"SENT": "sent", "SKIPPED": "quiet", "ON HOLD": "quiet", "RECEIVED": "good", "DENIED": "bad"}.get(state, "")
        updates = item.get("received") or []
        latest = updates[0] if updates else None
        due = item.get("next_date", "")
        overdue = bool(due) and due < today and state == "SENT" and not updates
        rows.append(
            f'<tr><td class="num">#{esc(item["number"])}</td><td>{esc(item["agency"])}<div class="sub">'
            f'{esc(item.get("asking", ""))}</div></td><td><span class="chip {tone}">{esc(state)}</span></td>'
            f'<td>{esc(item.get("sent_on", ""))}<div class="sub">{esc(item.get("ref", ""))}</div></td>'
            f'<td class="{"late" if overdue else ""}">{esc(due)}{" · due" if overdue else ""}</td>'
            f'<td>{esc(lab_module.EVENT_WORDS.get(latest["event"], "") + " " + latest["date"]) if latest else "—"}'
            + (f'<div class="sub">{esc(latest["summary"][:140])}</div>' if latest else "") + "</td></tr>")
    body = ('<table class="tracker"><thead><tr><th></th><th>Agency · asking for</th><th>Status</th><th>Sent</th>'
            "<th>Next date</th><th>Latest from the Mailman</th></tr></thead><tbody>" + "".join(rows) + "</tbody></table>")
    upcoming = "".join(f"<li>{esc(line)}</li>" for line in tracker.get("next", []))
    return (f"<section><h2>Records requests</h2>{body}<p class=\"src\">{esc(lab_module.TRACKER)} · updates handed "
            "over by the Mailman</p></section>" + (f"<section><h2>What's next</h2><ul>{upcoming}</ul></section>"
                                                   if upcoming else ""))


PAGES = {"anomalies": anomalies, "flags": flags, "foia": foia}
# Which wall screen shows each of the project's files (DECISIONS 167): a run or a chat turn reading one of these sends
# the Analyst to that screen, and the screen marks the part drawn from it. A path not here shows nothing. The world
# keeps the same table (scripts/nordic/interiors/lab_routine.gd SOURCES).
SOURCES = {f"{lab_module.DASH}{name}": "anomalies" for name in
           ("headline.csv", "value_hist.csv", "weekly.csv", "top_groups.csv")}
SOURCES.update({f"{lab_module.DASH}{name}": "flags" for name in
                ("checks.csv", "group_period.csv", "duplicates.csv", "bursts.csv")})
SOURCES[lab_module.TRACKER] = "foia"


def reading(detail: str) -> str:
    """The project file a step's words say is being read ("Reading outputs/dashboard/x.csv"), if a screen shows it."""
    words = " ".join(str(detail or "").split())
    path = words.removeprefix("Reading ").strip()
    return path if path in SOURCES else ""


def mark_focus(body: str, path: str) -> str:
    """The section drawn from `path` outlined in amber, with a tag saying the Lab lead is reading it."""
    if not path:
        return body
    parts = body.split("<section>")
    for index, part in enumerate(parts):
        if index and esc(path) in part.split("</section>", 1)[0]:
            return ("<section>".join(parts[:index]) + '<section class="focus"><div class="reading-tag">The Lab lead is '
                    "reading this now</div>" + "<section>".join(parts[index:]))
    return body
SUBHEADS = {"anomalies": "From the project's own files, read-only. Statistical red flags, not findings: a flag is not an "
                         "accusation.",
            "flags": "From the project's own files, read-only. A flag is not a finding: most flagged rows are fine.",
            "foia": "From the project's tracker and the replies the Mailman handed over. You send the requests; the Lab "
                    "lead never contacts an agency."}

STYLE = """
:root { color-scheme: dark; }
* { box-sizing: border-box; }
html { background: #1b1a18; color: #ece7dc; }
body { margin: 0; font: 20px/1.45 "Inter", "Noto Sans", "DejaVu Sans", sans-serif; padding: 36px 52px 56px; }
h1 { font-size: 42px; margin: 0 0 4px; font-weight: 650; letter-spacing: -0.01em; }
.kicker { color: #e0a45a; font-size: 19px; letter-spacing: 0.12em; text-transform: uppercase; margin: 0 0 4px; }
.sub-head { color: #a9a397; font-size: 19px; margin: 0 0 18px; }
h2 { font-size: 20px; margin: 28px 0 12px; font-weight: 600; color: #c3bdb0; text-transform: uppercase; letter-spacing: 0.08em; }
section { margin: 0 0 8px; }
.tiles { display: grid; grid-template-columns: repeat(4, 1fr); gap: 14px; }
.tile { background: #24231f; border: 1px solid #34322c; border-radius: 12px; padding: 16px 18px; }
.tile .big { font-size: 40px; font-weight: 650; color: #fbf7ee; line-height: 1.1; }
.tile .what { color: #a9a397; font-size: 17px; margin-top: 6px; }
.chart { width: 100%; display: block; }
.chart .grid { stroke: #2e2d29; stroke-width: 1; }
.chart .base { stroke: #6b675e; stroke-width: 1.5; }
.chart .axis { fill: #a9a397; font-size: 15px; }
.chart .label { fill: #ece7dc; font-size: 18px; }
.chart .value { fill: #ece7dc; font-size: 18px; font-weight: 600; }
.chart .note { fill: #a9a397; font-weight: 400; }
.legend { color: #c3bdb0; font-size: 17px; margin: 0 0 8px; }
.key { display: inline-block; width: 14px; height: 14px; border-radius: 3px; margin: 0 6px -1px 0; }
.src { color: #8a857a; font-size: 15px; margin: 6px 0 0; }
table { width: 100%; border-collapse: collapse; font-size: 18px; }
th { text-align: left; color: #a9a397; font-weight: 500; font-size: 15px; text-transform: uppercase; letter-spacing: 0.06em; padding: 6px 10px; border-bottom: 1px solid #3a3832; }
td { padding: 9px 10px; border-bottom: 1px solid #2c2b27; vertical-align: top; }
td .sub { color: #8f897d; font-size: 15px; margin-top: 2px; }
td.num { color: #e0a45a; font-weight: 650; width: 54px; }
td.late { color: #f0b37a; font-weight: 600; }
.chip { display: inline-block; padding: 3px 10px; border-radius: 999px; font-size: 15px; font-weight: 650; letter-spacing: 0.05em; border: 1px solid #555047; color: #d8d2c5; }
.chip.sent { border-color: #3987e5; color: #a9c9f2; }
.chip.good { border-color: #199e70; color: #9fe0c4; }
.chip.bad { border-color: #d95926; color: #f2b59a; }
.chip.quiet { color: #8f897d; }
ul { margin: 0; padding-left: 22px; } li { margin: 0 0 6px; }
code { font-family: "JetBrains Mono", "DejaVu Sans Mono", monospace; font-size: 0.9em; color: #e0c9a0; }
.empty { border: 1px solid #34322c; border-radius: 14px; padding: 48px; margin: 70px auto; max-width: 900px; text-align: center; }
.empty h2 { font-size: 36px; color: #ece7dc; text-transform: none; letter-spacing: 0; margin: 0 0 12px; }
.empty p { color: #a9a397; font-size: 21px; }
.empty.small { margin: 0; padding: 22px 28px; text-align: left; max-width: none; }
.empty.small h3 { font-size: 24px; margin: 0 0 6px; }
.empty.small p { font-size: 18px; }
.sample-band { font: 600 22px/1 "DejaVu Sans", sans-serif; letter-spacing: 0.3em; color: #e8e6df; border: 2px dashed #bdbab2; border-radius: 10px; padding: 12px 18px; margin: 0 0 24px; display: inline-block; }
.sample .tile .big { color: #e8e6df; }
section.focus { outline: 4px solid #e0a45a; outline-offset: 12px; border-radius: 6px; }
.reading-tag { display: inline-block; background: #e0a45a; color: #1b1a18; font-weight: 700; font-size: 17px; letter-spacing: 0.08em; text-transform: uppercase; padding: 4px 12px; border-radius: 6px; margin: 6px 0 0; }
.foot { color: #8a857a; font-size: 15px; margin-top: 26px; border-top: 1px solid #2c2b27; padding-top: 10px; }
"""


def render(name: str, desk, focus: str = "") -> str | None:
    """The page for one lab screen, or None for a name that isn't one. `focus`: the project file the Lab lead's run or
    chat turn is reading now (the server's record, never the request's), its part outlined."""
    if name not in PAGES:
        return None
    title = lab_module.SCREEN_TITLES[name]
    sample = bool(desk is not None and desk.fake)
    band = '<div class="sample-band">SAMPLE · OFFLINE TEST SERVER</div>' if sample else ""
    if desk is None or not desk.present():
        body = ('<div class="empty"><h2>The lab is empty</h2><p>The Lab lead hasn\'t joined yet: the charter doesn\'t '
                "name it. Its screens show the project's own data once it does.</p></div>")
    else:
        if not desk.data:
            desk.load(force=True)
        data = desk.data
        if not data.get("exists"):
            body = (f'<div class="empty"><h2>No project</h2><p>There is no project at '
                    f'{esc(lab_module.shown_path(desk.root()))}.</p></div>')
        else:
            body = (f'<p class="kicker">Project Lab · {esc(lab_module.PROJECT_NAME)}</p><h1>{esc(title)}</h1>'
                    f'<p class="sub-head">{esc(SUBHEADS[name])}</p>'
                    + mark_focus(PAGES[name](data), focus if SOURCES.get(focus) == name else "")
                    + f'<p class="foot">{esc(lab_module.shown_path(desk.root()))} · nothing here is a model\'s words</p>')
    full = f"SAMPLE · {title}" if sample else title
    return (f'<!doctype html><html lang="en" class="{"sample" if sample else "real"}"><head><meta charset="utf-8">'
            f"<title>{esc(full)}</title><style>{STYLE}</style></head><body>{band}{body}</body></html>")
