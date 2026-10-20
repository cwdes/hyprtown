"""Drawing a chart record (charts.py, DECISIONS 203): fixed server code, one style for every agent. Agents never send
code; this reads the record and nothing else.

The look, for the Nordic interiors (docs/ART_DIRECTION.md: warm lamplight, smoked oak, calm and quiet): a warm charcoal
surface (and a warm paper one for light schemes), cool-white ink, hairline grid, the project's one face (Chakra Petch),
and four series hues: glacier blue, rust, moss and brass. The palette was run through the dataviz validator against both
surfaces (lightness band, chroma floor, adjacent CVD separation >= 8, normal-vision floor >= 15, 3:1 contrast: all pass;
the first three also pass all-pairs). Marks after the dataviz skill's specs: bars at most 24 px thick with a 4 px
rounded data-end, square at the baseline, a 2 px surface gap between neighbours; 2 px lines; markers at least 8 px with a
2 px surface ring; a legend only for two or more series; values in ink, never in the series colour.

A value the server couldn't find in its source is drawn hollow and hatched with a dagger (†), and the footnote says
which; a chart built from other people's words says so under it. Sizes are in logical pixels (the PNG is twice that).
"""
from __future__ import annotations

import math
from datetime import date
from pathlib import Path
from typing import Callable

from .charts import compact, point_path
from .store import REPO_ROOT

W, H = 640, 400  # logical size; drawn at 2x
SCALE = 2
DPI = 72 * SCALE  # a point is one logical pixel, drawn SCALE device pixels wide

DARK = {"surface": "#1d1c1a", "ink": "#f0ece4", "secondary": "#c3bdb0", "muted": "#8f897d", "grid": "#2e2c29",
        "axis": "#45423d", "warn": "#e0a45a", "series": ("#4f86c9", "#cf6a37", "#2f9a72", "#bf8a22")}
LIGHT = {"surface": "#f7f4ee", "ink": "#1b1a18", "secondary": "#55514a", "muted": "#77726a", "grid": "#e4dfd5",
         "axis": "#c9c2b5", "warn": "#8a5a00", "series": ("#2f6db5", "#c35a26", "#168c66", "#b58200")}
FONTS = REPO_ROOT / "assets" / "fonts" / "chakra_petch"
FAMILY = "Chakra Petch"
_ready = False


def _setup():
    global _ready
    import matplotlib
    matplotlib.use("Agg")
    from matplotlib import font_manager
    if not _ready:
        for path in sorted(FONTS.glob("*.ttf")):
            try:
                font_manager.fontManager.addfont(str(path))
            except (OSError, RuntimeError):
                pass
        _ready = True
    import matplotlib.pyplot as plt
    families = {f.name for f in font_manager.fontManager.ttflist}
    plt.rcParams["font.family"] = FAMILY if FAMILY in families else "DejaVu Sans"
    plt.rcParams["hatch.linewidth"] = 1.2
    return plt


def px(n: float) -> float:
    """Logical pixels in points, matplotlib's unit: at DPI (72 x SCALE) a point is one logical pixel."""
    return float(n)


def render_all(chart: dict, folder: Path, name_of: Callable[[str], str]) -> None:
    render(chart, folder / f"{chart['id']}.png", DARK, name_of)
    render(chart, folder / f"{chart['id']}.light.png", LIGHT, name_of)
    if chart.get("private"):
        from .charts import outside
        render_outside(outside(chart, name_of), folder / f"{chart['id']}.outside.png", DARK)


# ---- the frame: title, legend, footnotes ----------------------------------------------------------------------------

def height_for(chart: dict) -> float:
    if chart["kind"] == "table":
        rows = len({p["x"] for s in chart["series"] for p in s["points"]})
        return 112 + (20 if chart.get("subtitle") else 0) + 28 * rows + 18 * notes_count(chart)
    if chart["kind"] == "bar" and horizontal(chart):
        bars = len({p["x"] for s in chart["series"] for p in s["points"]})
        return max(H, 190 + bars * (18 + 14 * len(chart["series"])) + 20 * notes_count(chart))
    return H + 20 * max(0, notes_count(chart) - 2)


def notes_count(chart: dict) -> int:
    return 2 + bool(chart.get("tainted") or chart.get("private"))


def short_ref(ref: str) -> str:
    if ref.startswith("url:"):
        address = ref[4:].split("://", 1)[-1]
        host, _, rest = address.partition("/")
        tail = rest.rsplit("/", 1)[-1]
        return host + ("/…/" + tail[:28] if tail else "")
    return ref[:40]


def render(chart: dict, out: Path, theme: dict, name_of: Callable[[str], str]) -> None:
    plt = _setup()
    height = height_for(chart)
    fig = plt.figure(figsize=(W / 72, height / 72), dpi=DPI, facecolor=theme["surface"])
    try:
        top = draw_header(fig, chart, theme, height)
        bottom = draw_footer(fig, chart, theme, height, name_of)
        body = {"bar": draw_bar, "line": draw_line, "table": draw_table, "timeline": draw_timeline,
                "network": draw_network}[chart["kind"]]
        body(fig, chart, theme, top, bottom, height)
        fig.savefig(out, dpi=DPI, facecolor=theme["surface"])
    finally:
        plt.close(fig)


def draw_header(fig, chart: dict, theme: dict, height: float) -> float:
    """Title, subtitle and (for two or more series) the legend; returns the y (figure fraction) below them."""
    y = height - 18
    fig.text(20 / W, y / height, chart["title"], color=theme["ink"], fontsize=17, fontweight="semibold",
             va="top", ha="left")
    y -= 26
    if chart.get("subtitle"):
        fig.text(20 / W, y / height, chart["subtitle"], color=theme["secondary"], fontsize=12, va="top", ha="left")
        y -= 20
    if chart.get("sample"):
        fig.text(1 - 20 / W, (height - 20) / height, "SAMPLE", color=theme["muted"], fontsize=11, va="top",
                 ha="right", fontweight="semibold")
    series = chart.get("series") or []
    if len(series) >= 2 and chart["kind"] != "table":
        x = 20.0
        for n, one in enumerate(series):
            fig.patches.append(_swatch(fig, x / W, (y - 11) / height, 10 / W, 10 / height, theme["series"][n]))
            label = fig.text((x + 15) / W, (y - 6) / height, one["name"], color=theme["secondary"], fontsize=11,
                             va="center", ha="left")
            x += 15 + 7.2 * len(one["name"]) + 22
        y -= 22
    if chart.get("y_label") and chart["kind"] in ("bar", "line") and not (chart["kind"] == "bar" and horizontal(chart)):
        y -= 8
        fig.text(20 / W, y / height, chart["y_label"], color=theme["muted"], fontsize=10.5, va="top", ha="left")
        y -= 16
    return (y - 14) / height


def _swatch(fig, x, y, w, h, color):
    from matplotlib.patches import FancyBboxPatch
    return FancyBboxPatch((x, y), w, h, boxstyle="round,pad=0,rounding_size=0.004", transform=fig.transFigure,
                          facecolor=color, edgecolor="none", figure=fig)


def draw_footer(fig, chart: dict, theme: dict, height: float, name_of) -> float:
    """Its marks and sources, bottom up; returns the y (figure fraction) above them."""
    y = 14.0
    who = name_of(chart.get("by", ""))
    sources = ", ".join(short_ref(r) for r in chart.get("sources", [])[:4])
    more = len(chart.get("sources", [])) - 4
    line = f"{who} · {str(chart.get('created_at', ''))[:10]} · Sources: {sources}" + (f" +{more}" if more > 0 else "")
    fig.text(20 / W, y / height, _fit(line, 96), color=theme["muted"], fontsize=10, va="bottom", ha="left")
    y += 18
    marks = []
    if chart.get("tainted"):
        marks.append("Built from other people's words")
    if chart.get("private"):
        marks.append("Private to its lane: counts only outside it")
    if marks:
        fig.text(20 / W, y / height, "◆ " + " · ".join(marks), color=theme["secondary"], fontsize=10, va="bottom",
                 ha="left")
        y += 18
    missing = chart.get("unverified") or []
    if not missing:
        fig.text(20 / W, y / height, "Every value found in the record it names", color=theme["secondary"],
                 fontsize=10, va="bottom", ha="left")
        y += 18
    if missing:
        named = ", ".join(_point_name(chart, path) for path in missing[:4]) + (" …" if len(missing) > 4 else "")
        fig.text(20 / W, y / height, _fit(f"† Not found in its source, so marked: {named}", 92),
                 color=theme["warn"], fontsize=10, va="bottom", ha="left")
        y += 18
    return (y + 8) / height


def _fit(text: str, most: int) -> str:
    return text if len(text) <= most else text[: most - 1] + "…"


def _point_name(chart: dict, path: str) -> str:
    if path.startswith("nodes["):
        return chart["nodes"][int(path[6:-1])]["label"]
    if path.startswith("edges["):
        edge = chart["edges"][int(path[6:-1])]
        names = {node["id"]: node["label"] for node in chart["nodes"]}
        return f"{names.get(edge['from'], edge['from'])}–{names.get(edge['to'], edge['to'])}"
    s, p = (int(n) for n in path.replace("series[", "").replace("].points[", " ").rstrip("]").split())
    series = chart["series"][s]
    return series["points"][p]["x"] + (f" ({series['name']})" if len(chart["series"]) > 1 else "")


def missing(chart: dict, s: int, p: int) -> bool:
    return point_path(s, p) in set(chart.get("unverified") or [])


def plot_axes(fig, theme: dict, top: float, bottom: float, left: float = 64, right: float = 24):
    ax = fig.add_axes((left / W, bottom, 1 - (left + right) / W, top - bottom))
    ax.set_facecolor(theme["surface"])
    for side in ("top", "right", "left"):
        ax.spines[side].set_visible(False)
    ax.spines["bottom"].set_color(theme["axis"])
    ax.spines["bottom"].set_linewidth(px(1))
    ax.tick_params(colors=theme["muted"], labelsize=10.5, length=0, pad=6)
    for label in ax.get_xticklabels() + ax.get_yticklabels():
        label.set_color(theme["muted"])
    ax.grid(axis="y", color=theme["grid"], linewidth=px(1))
    ax.set_axisbelow(True)
    return ax


def nice_limits(values: list[float]) -> tuple[float, float]:
    low, high = min(0.0, *values), max(0.0, *values)
    if low == high:
        high = low + 1
    span = high - low
    step = 10 ** math.floor(math.log10(span / 4)) if span > 0 else 1
    for mult in (1, 2, 2.5, 5, 10):
        if span / (step * mult) <= 5:
            step *= mult
            break
    return math.floor(low / step) * step, math.ceil(high / step) * step


def value_axis(ax, chart: dict, values: list[float], axis: str = "y") -> tuple[float, float]:
    from matplotlib.ticker import FuncFormatter, MaxNLocator
    low, high = nice_limits(values)
    head = (high - low) * 0.08
    (ax.set_ylim if axis == "y" else ax.set_xlim)(low, high + (head if high > 0 else 0))
    target = ax.yaxis if axis == "y" else ax.xaxis
    target.set_major_locator(MaxNLocator(nbins=5, steps=[1, 2, 2.5, 5, 10]))
    target.set_major_formatter(FuncFormatter(lambda v, _: compact(v, chart.get("unit", ""))))
    if axis == "x":
        ax.grid(axis="y", visible=False)
        ax.grid(axis="x", color=ax.yaxis.get_gridlines()[0].get_color() if ax.yaxis.get_gridlines() else "#333",
                linewidth=px(1))
    return low, high


# ---- bars ----------------------------------------------------------------------------------------------------------

def horizontal(chart: dict) -> bool:
    labels = list(dict.fromkeys(p["x"] for s in chart["series"] for p in s["points"]))
    return len(labels) > 10 or max(len(x) for x in labels) > 9


def rounded_bar(ax, at: float, thick: float, value: float, color: str, theme: dict, flat: bool, hollow: bool,
                rx: float, ry: float):
    """One bar from the baseline at 0: its data-end rounded (rx, ry: a 4 px radius in data units along x and y),
    square at the baseline. `flat`: a horizontal bar."""
    from matplotlib.patches import FancyBboxPatch, Rectangle
    if value == 0:
        return
    length = abs(value)
    sign = 1 if value > 0 else -1
    across = ry if flat else rx
    scale = min(1.0, thick / 2 / across) if across else 1.0  # a thin bar's corner fits its thickness
    rx, ry = rx * scale, ry * scale
    kw = {"facecolor": theme["surface"] if hollow else color, "edgecolor": color if hollow else "none",
          "linewidth": px(1.5) if hollow else 0, "hatch": "////" if hollow else None, "zorder": 3,
          "boxstyle": f"round,pad=0,rounding_size={rx}", "mutation_aspect": ry / rx if rx else 1}
    if flat:
        ax.add_patch(FancyBboxPatch((0 if sign > 0 else -length, at - thick / 2), length, thick, **kw))
        cover = min(rx, length)
        if not hollow:
            ax.add_patch(Rectangle((0 if sign > 0 else -cover, at - thick / 2), cover, thick, facecolor=color,
                                   edgecolor="none", zorder=3))
    else:
        ax.add_patch(FancyBboxPatch((at - thick / 2, 0 if sign > 0 else -length), thick, length, **kw))
        cover = min(ry, length)
        if not hollow:
            ax.add_patch(Rectangle((at - thick / 2, 0 if sign > 0 else -cover), thick, cover, facecolor=color,
                                   edgecolor="none", zorder=3))


def draw_bar(fig, chart: dict, theme: dict, top: float, bottom: float, height: float) -> None:
    series = chart["series"]
    labels = list(dict.fromkeys(p["x"] for s in series for p in s["points"]))
    flat = horizontal(chart)
    longest = max(len(x) for x in labels)
    left = min(200, 24 + 7.0 * longest) if flat else 64
    ax = plot_axes(fig, theme, top, bottom + 26 / height, left=left, right=40 if flat else 24)
    values = [p["y"] for s in series for p in s["points"]]
    k = len(series)
    if flat:
        ax.grid(axis="y", visible=False)
        value_axis(ax, chart, values, "x")
        ax.set_ylim(len(labels) - 0.5, -0.5)
        ax.spines["bottom"].set_visible(False)
        ax.spines["left"].set_visible(True)
        ax.spines["left"].set_color(theme["axis"])
        ax.set_yticks(range(len(labels)), labels)
        ax.grid(axis="x", color=theme["grid"], linewidth=px(1))
    else:
        value_axis(ax, chart, values, "y")
        ax.set_xlim(-0.5, len(labels) - 0.5)
        ax.set_xticks(range(len(labels)), labels)
    for label in ax.get_xticklabels() + ax.get_yticklabels():
        label.set_color(theme["muted"])
    fig.canvas.draw()
    box = ax.get_window_extent()
    (x0, x1), (y0, y1) = ax.get_xlim(), ax.get_ylim()
    per_x = box.width / SCALE / abs(x1 - x0)  # logical px per data unit
    per_y = box.height / SCALE / abs(y1 - y0)
    slot_px = per_y if flat else per_x  # one category's room, in logical px
    gap = 2.0
    thick_px = min(24.0, (slot_px * 0.72 - gap * (k - 1)) / k)
    thick = thick_px / slot_px
    step = (thick_px + gap) / slot_px
    rx, ry = 4.0 / per_x, 4.0 / per_y
    shown = 0
    for s, one in enumerate(series):
        color = theme["series"][s]
        index = {p["x"]: n for n, p in enumerate(one["points"])}
        for n, label in enumerate(labels):
            if label not in index:
                continue
            p = index[label]
            value = one["points"][p]["y"]
            at = n - (k - 1) * step / 2 + s * step
            hollow = missing(chart, s, p)
            rounded_bar(ax, at, thick, value, color, theme, flat, hollow, rx, ry)
            if len(labels) * k <= 12 or hollow:
                words = compact(value, chart.get("unit", "")) + (" †" if hollow else "")
                if flat:
                    ax.annotate(words, (value, at), xytext=(6 if value >= 0 else -6, 0), textcoords="offset points",
                                ha="left" if value >= 0 else "right", va="center", fontsize=10.5,
                                color=theme["warn"] if hollow else theme["secondary"])
                else:
                    ax.annotate(words, (at, value), xytext=(0, 5 if value >= 0 else -5), textcoords="offset points",
                                ha="center", va="bottom" if value >= 0 else "top", fontsize=10.5,
                                color=theme["warn"] if hollow else theme["secondary"])
                shown += 1


# ---- lines ---------------------------------------------------------------------------------------------------------

def draw_line(fig, chart: dict, theme: dict, top: float, bottom: float, height: float) -> None:
    series = chart["series"]
    dated = all(len(p["x"]) == 10 and p["x"][4] == "-" for s in series for p in s["points"])
    labels = list(dict.fromkeys(p["x"] for s in series for p in s["points"]))
    if dated:
        labels.sort()
    ax = plot_axes(fig, theme, top, bottom + 26 / height, right=70)
    values = [p["y"] for s in series for p in s["points"]]
    value_axis(ax, chart, values, "y")
    if dated:
        import matplotlib.dates as mdates
        def where(x): return mdates.date2num(date.fromisoformat(x))
        locator = mdates.AutoDateLocator(minticks=3, maxticks=7)
        ax.xaxis.set_major_locator(locator)
        concise = mdates.ConciseDateFormatter(locator)
        concise.offset_formats = ["", "%Y", "%Y", "%Y", "%Y", "%Y"]
        ax.xaxis.set_major_formatter(concise)
        ax.xaxis.get_offset_text().set_color(theme["muted"])
    else:
        index = {x: n for n, x in enumerate(labels)}
        def where(x): return index[x]
        ax.set_xticks(range(len(labels)), labels if len(labels) <= 12 else
                      [x if n % math.ceil(len(labels) / 10) == 0 else "" for n, x in enumerate(labels)])
        ax.set_xlim(-0.3, len(labels) - 0.7)
    for label in ax.get_xticklabels() + ax.get_yticklabels():
        label.set_color(theme["muted"])
    for s, one in enumerate(series):
        color = theme["series"][s]
        points = sorted(enumerate(one["points"]), key=lambda pair: where(pair[1]["x"]))
        xs = [where(p["x"]) for _, p in points]
        ys = [p["y"] for _, p in points]
        ax.plot(xs, ys, color=color, linewidth=px(2), solid_joinstyle="round", solid_capstyle="round", zorder=3)
        for (n, p), x, y in zip(points, xs, ys):
            hollow = missing(chart, s, n)
            if hollow or len(points) <= 16 or (n, p) == points[-1]:
                ax.plot([x], [y], marker="o", markersize=px(9), markerfacecolor=theme["surface"] if hollow else color,
                        markeredgecolor=color if hollow else theme["surface"], markeredgewidth=px(2), zorder=4,
                        linestyle="none")
            if hollow:
                ax.annotate("†", (x, y), xytext=(0, 7), textcoords="offset points", ha="center", va="bottom",
                            color=theme["warn"], fontsize=11)
        ax.annotate(compact(ys[-1], chart.get("unit", "")), (xs[-1], ys[-1]), xytext=(8, 0),
                    textcoords="offset points", ha="left", va="center", fontsize=10.5, color=theme["secondary"],
                    annotation_clip=False)


# ---- tables --------------------------------------------------------------------------------------------------------

def draw_table(fig, chart: dict, theme: dict, top: float, bottom: float, height: float) -> None:
    series = chart["series"]
    labels = list(dict.fromkeys(p["x"] for s in series for p in s["points"]))
    columns = [chart.get("x_label") or ""] + [s["name"] for s in series]
    widths = [W - 40 - 140 * len(series)] + [140] * len(series)
    y = top * height - 6
    x = 20.0
    for c, (name, width) in enumerate(zip(columns, widths)):
        fig.text((x + (width - 8 if c else 0)) / W, y / height, name, color=theme["muted"], fontsize=11,
                 ha="right" if c else "left", va="top")
        x += width
    y -= 24
    from matplotlib.lines import Line2D
    fig.add_artist(Line2D([20 / W, 1 - 20 / W], [(y + 4) / height] * 2, color=theme["axis"], linewidth=px(1)))
    for label in labels:
        x = 20.0
        fig.text(x / W, y / height, _fit(label, 40), color=theme["ink"], fontsize=11.5, ha="left", va="top")
        x += widths[0]
        for s, one in enumerate(series):
            found = next(((n, p) for n, p in enumerate(one["points"]) if p["x"] == label), None)
            if found:
                n, p = found
                hollow = missing(chart, s, n)
                fig.text((x + 140 - 8) / W, y / height, compact(p["y"], chart.get("unit", "")) + (" †" if hollow else ""),
                         color=theme["warn"] if hollow else theme["ink"], fontsize=11.5, ha="right", va="top")
            x += 140
        y -= 28
        fig.add_artist(Line2D([20 / W, 1 - 20 / W], [(y + 6) / height] * 2, color=theme["grid"], linewidth=px(1)))


# ---- timelines -----------------------------------------------------------------------------------------------------

def draw_timeline(fig, chart: dict, theme: dict, top: float, bottom: float, height: float) -> None:
    import matplotlib.dates as mdates
    series = chart["series"]
    ax = plot_axes(fig, theme, top, bottom + 20 / height, left=30, right=30)
    ax.grid(False)
    ax.set_yticks([])
    ax.spines["bottom"].set_visible(False)
    days = [mdates.date2num(date.fromisoformat(p["x"])) for s in series for p in s["points"]]
    pad = max(5.0, (max(days) - min(days)) * 0.08)
    ax.set_xlim(min(days) - pad, max(days) + pad)
    ax.set_ylim(-1, 1)
    ax.axhline(0, color=theme["axis"], linewidth=px(1.5), zorder=1)
    locator = mdates.AutoDateLocator(minticks=3, maxticks=6)
    ax.xaxis.set_major_locator(locator)
    ax.xaxis.set_major_formatter(mdates.ConciseDateFormatter(locator, show_offset=False))
    for label in ax.get_xticklabels():
        label.set_color(theme["muted"])
    events = sorted(((mdates.date2num(date.fromisoformat(p["x"])), s, n, p) for s, one in enumerate(series)
                     for n, p in enumerate(one["points"])), key=lambda e: e[0])
    for i, (day, s, n, p) in enumerate(events):
        color = theme["series"][s]
        hollow = missing(chart, s, n)
        up = i % 2 == 0
        level = (0.32 + 0.3 * ((i // 2) % 2)) * (1 if up else -1)
        ax.plot([day, day], [0, level * 0.82], color=theme["axis"], linewidth=px(1), zorder=1)
        ax.plot([day], [0], marker="o", markersize=px(10), markerfacecolor=theme["surface"] if hollow else color,
                markeredgecolor=color if hollow else theme["surface"], markeredgewidth=px(2), zorder=3)
        words = p["label"] + (f" · {compact(p['y'], chart.get('unit', ''))}" if "y" in p else "")
        ax.text(day, level, _fit(words, 34) + (" †" if hollow else ""), ha="center",
                va="bottom" if up else "top", fontsize=10.5, color=theme["warn"] if hollow else theme["ink"])
        ax.text(day, level + (0.13 if up else -0.13), p["x"], ha="center", va="bottom" if up else "top",
                fontsize=9.5, color=theme["muted"])


# ---- networks ------------------------------------------------------------------------------------------------------

def draw_network(fig, chart: dict, theme: dict, top: float, bottom: float, height: float) -> None:
    ax = plot_axes(fig, theme, top, bottom, left=20, right=20)
    ax.grid(False)
    ax.set_xticks([])
    ax.set_yticks([])
    ax.spines["bottom"].set_visible(False)
    nodes = chart["nodes"]
    box = ax.get_position()
    ratio = (box.width * W) / (box.height * height)
    ax.set_xlim(-1.45 * ratio, 1.45 * ratio)
    ax.set_ylim(-1.3, 1.3)
    where = {}
    for n, node in enumerate(nodes):
        angle = math.pi / 2 - 2 * math.pi * n / len(nodes)
        where[node["id"]] = (math.cos(angle) * ratio * 0.95, math.sin(angle))
    bad = set(chart.get("unverified") or [])
    for e, edge in enumerate(chart["edges"]):
        (x0, y0), (x1, y1) = where[edge["from"]], where[edge["to"]]
        hollow = f"edges[{e}]" in bad
        ax.plot([x0, x1], [y0, y1], color=theme["warn"] if hollow else theme["muted"], linewidth=px(1.5),
                linestyle=(0, (1, 3)) if hollow else "-", zorder=1)
        if edge.get("label") or hollow:
            ax.text((x0 + x1) / 2, (y0 + y1) / 2, (edge.get("label") or "") + (" †" if hollow else ""), fontsize=9.5,
                    ha="center", va="center", color=theme["warn"] if hollow else theme["secondary"],
                    bbox={"facecolor": theme["surface"], "edgecolor": "none", "pad": 1.5})
    for n, node in enumerate(nodes):
        x, y = where[node["id"]]
        hollow = f"nodes[{n}]" in bad
        color = theme["series"][0]
        ax.plot([x], [y], marker="o", markersize=px(14), markerfacecolor=theme["surface"] if hollow else color,
                markeredgecolor=color if hollow else theme["surface"], markeredgewidth=px(2), zorder=3)
        dx, dy = x / max(ratio, 1e-6), y
        ax.annotate(node["label"] + (" †" if hollow else ""), (x, y), xytext=(dx * 14, dy * 14 - (2 if dy < 0 else 0)),
                    textcoords="offset points", ha="left" if dx > 0.2 else "right" if dx < -0.2 else "center",
                    va="bottom" if dy > 0.2 else "top" if dy < -0.2 else "center", fontsize=11,
                    color=theme["warn"] if hollow else theme["ink"])


# ---- a private chart outside its lane ------------------------------------------------------------------------------

def render_outside(shown: dict, out: Path, theme: dict) -> None:
    """Counts only: what the chart is (a kind, how many values) and, for counts, their total. No label, no title."""
    plt = _setup()
    height = 220
    fig = plt.figure(figsize=(W / 72, height / 72), dpi=DPI, facecolor=theme["surface"])
    try:
        fig.text(20 / W, (height - 18) / height, shown["title"], color=theme["ink"], fontsize=17,
                 fontweight="semibold", va="top")
        big = compact(shown["total"]) if "total" in shown else str(shown["points"])
        fig.text(20 / W, (height - 64) / height, big, color=theme["ink"], fontsize=48, fontweight="semibold", va="top")
        what = (f"in all, over {shown['points']} values" if "total" in shown else f"values in a {shown['kind']} chart")
        fig.text(20 / W, (height - 130) / height, what, color=theme["secondary"], fontsize=13, va="top")
        fig.text(20 / W, 16 / height, "Its labels and values stay in the lane; the owner sees it whole in Hyprtown.",
                 color=theme["muted"], fontsize=10.5, va="bottom")
        fig.savefig(out, dpi=DPI, facecolor=theme["surface"])
    finally:
        plt.close(fig)
