"""Eyes: pictures of a task's private copy of the world, for the lead while it works and for the review.

A picture is taken by Godot in a sandboxed window (sandbox.run with window=True, as the private copy of
Godot that sandboxed_godot makes) and photographs the world opened from the scene the bake saved, as the game does,
offline, with its runtime furniture, so it shows what the world would load.
The lead calls `look` while it works; when it finishes, the same views are taken of the change and of the
user's branch, and the review shows them side by side.

Every camera comes from a model, so each is checked against a strict pattern before it becomes a single
argument to tools/shot.gd, which contractors cannot change. The pictures come back from a process that
ran contractor code, so only plain JPEG files inside the run's own folder are ever read.
"""
from __future__ import annotations

import asyncio
import os
import re
from dataclasses import dataclass, field
from pathlib import Path

from . import sandbox
from .checks import SCENE, _excerpt, bake
from .concurrency import godot_turn
from .store import agora_home
from .workspace import PolicyError, detached_copy, git, remove_detached

MAX_VIEWS = 4
RENDER_TIMEOUT = 300.0
# Every picture's size: a 16:9 frame of its own (shot.gd --size), not the window's, which the compositor may tile to
# any shape (Hyprland gave 626x339 and 621x688 on 16 Oct). A camera's field of view is the frame's height, so the
# picture is wide (60 degrees high is about 90 across). Shrunk to --max-width for the model and the phone.
FRAME = "1600x900"

_NUMBER = r"-?\d{1,4}(?:\.\d{1,4})?"
_POINT = rf"{_NUMBER}\s*,\s*{_NUMBER}\s*,\s*{_NUMBER}"
CAMERA = re.compile(rf"^\s*({_POINT})\s*>\s*({_POINT})\s*(?:@\s*(\d{{2,3}}(?:\.\d{{1,2}})?))?\s*$")
VIEW = re.compile(r"^view:[A-Za-z][A-Za-z0-9_-]{0,39}$")
JPEG = b"\xff\xd8\xff"
MAX_IMAGE_BYTES = 4_000_000
HOW = ("a named viewpoint like 'view:Overview', a camera like '0.5,1.7,11 > 0,1,-2 @60' (where it stands > "
       "what it looks at, in metres with y up and the ground at 0, then an optional field of view), or a place like 'place:my house front stair from west 6m' (a place by name, as people call it, then "
       "optionally the side to look from and the distance); any of them may end with a state of the world after a "
       "'|', like 'place:lodge office | lights off, blinds down' or '| dusk'")
# A camera on a named place of the Nordic world (scripts/nordic/places.gd), as someone standing there would see it:
# "place:<words>[ from <side>][ <n>m]", which reaches tools/shot.gd as one argument, "place:<words>|<side>|<metres>"
# (either part empty). Its own normalized form passes again unchanged, since a run's looks are kept and re-checked.
SIDES = ("north", "south", "east", "west", "front", "back", "left", "right", "above", "inside")
PLACE_WORDS = re.compile(r"^[a-z0-9' -]{2,60}$")
PLACE_SAID = re.compile(r"^[A-Za-z0-9' .\-]{1,90}$")
PLACE_TAIL = re.compile(r"^(?P<words>.*?)(?:\s+from\s+(?P<side>[a-z]+))?(?:\s+(?P<metres>[\d.]+)\s*m)?$")
METRES = re.compile(r"^\d{1,2}(?:\.\d{1,2})?$")
NEAREST_METRES, FARTHEST_METRES = 1.5, 80.0
# What tools/shot.gd prints of a place camera: a place's name (from the world's own list, but read from a process that
# ran contractor code, so held to the same plain words).
PLACE_NAME = re.compile(r"^[a-z0-9' -]{1,60}$")
# A camera's state of the world (DECISIONS 260; scripts/nordic/switches.gd, whose words these must match): items split by
# commas or "and", each "[which] <kind> <value>" (which: a few words naming the thing or its room, or none) or a time of
# day, so a picture shows the office with its lights off rather than only as the world starts. Normalized to
# "office lights off, blinds down, dusk", which reaches tools/shot.gd after the camera's last "|" and passes again
# unchanged. What shot.gd says back: what each picture showed switched, the items nothing switches so, the switches.
STATE_KINDS = {"lights": "lights", "light": "lights", "lamps": "lights", "lamp": "lights", "blinds": "blinds",
               "blind": "blinds", "shades": "blinds", "curtains": "blinds"}
STATE_VALUES = {"lights": {"on": "on", "off": "off", "out": "off"},
                "blinds": {"up": "up", "down": "down", "open": "up", "raised": "up", "closed": "down", "shut": "down",
                           "lowered": "down"}}
TIMES = {"day": "day", "daytime": "day", "overcast": "day", "dusk": "dusk", "evening": "dusk", "sunset": "dusk"}
STATE_SAID = re.compile(r"^[A-Za-z' ,]{1,120}$")
STATE_WHICH = re.compile(r"^[a-z']+(?: [a-z']+){0,3}$")
STATE_FILLER = ("the", "all", "my", "its", "turned", "switched", "is", "are", "with")
MAX_STATE_ITEMS = 4
STATE_HOW = ("items like 'lights off', 'office lights off' or 'blinds down', or a time of day ('day' or 'dusk'), "
             "split by commas")
STATE_SHOWN = re.compile(r"^[a-z0-9' ,|=-]{0,200}$")


def cameras(views: object) -> list[str]:
    """The model's views as shot.gd camera arguments, or a PolicyError that says how to write them."""
    if not isinstance(views, list) or not 1 <= len(views) <= MAX_VIEWS:
        raise PolicyError(f"views must be a list of 1 to {MAX_VIEWS} views, each {HOW}.")
    specs = []
    for view in views:
        text, said = split_state(view.strip() if isinstance(view, str) else "")
        specs.append(camera(text, view) + (f"|{state(said)}" if said.strip() else ""))
    return specs


def split_state(text: str) -> tuple[str, str]:
    """A view and its state, split as tools/shot.gd splits them: after a place's fourth "|" field (its second, when the
    place is written in words), after any other camera's second."""
    is_place = text[:6].lower() == "place:"
    fields = text.split("|")
    if len(fields) == (4 if is_place else 2) or (is_place and len(fields) == 2):
        return "|".join(fields[:-1]).strip(), fields[-1]
    return text, ""


def camera(text: str, view: object = None) -> str:
    """One view without its state, normalized, or a PolicyError."""
    if VIEW.match(text):
        return text
    if text[:6].lower() == "place:":
        return place(text)
    match = CAMERA.match(text)
    if not match:
        raise PolicyError(f"Can't read the view {view if view is not None else text!r}. Use {HOW}.")
    fov = float(match.group(3) or 70)
    if not 20 <= fov <= 120:
        raise PolicyError("The field of view must be between 20 and 120 degrees.")
    return f"{match.group(1)} > {match.group(2)} @{fov:g}"


def state(text: str) -> str:
    """A state of the world for a picture in its normal form ("office lights off, blinds down, dusk"), or a PolicyError
    that says how to write one."""
    said = " ".join(text.replace("\u2019", "'").split())
    if not STATE_SAID.match(said):
        raise PolicyError(f"Can't read the state {text.strip()!r}: {STATE_HOW}.")
    items: list[str] = []
    time = ""
    for part in re.split(r",|\band\b", said.lower()):
        words = [word for word in part.split() if word not in STATE_FILLER]
        if not words:
            continue
        if len(words) == 1 and words[0] in TIMES:
            time = TIMES[words[0]]
            continue
        if words[0] == "night":
            raise PolicyError("The world's times of day are day and dusk (no night).")
        if len(words) >= 2 and words[-2] in STATE_KINDS and words[-1] in STATE_VALUES[STATE_KINDS[words[-2]]]:
            kind = STATE_KINDS[words[-2]]
            which = " ".join(words[:-2])
            if which and not STATE_WHICH.match(which):
                raise PolicyError(f"Name the thing in a few plain words, like 'office lights off' (not {part.strip()!r}).")
            items.append(" ".join(filter(None, [which, kind, STATE_VALUES[kind][words[-1]]])))
            continue
        raise PolicyError(f"Can't read {part.strip()!r} in a state: {STATE_HOW}.")
    if not items and not time:
        raise PolicyError(f"The state after '|' is empty: {STATE_HOW}.")
    if len(items) > MAX_STATE_ITEMS:
        raise PolicyError(f"At most {MAX_STATE_ITEMS} things switched in one picture.")
    return ", ".join(items + ([time] if time else []))


def states_from(output: str, count: int) -> tuple[dict[int, str], list[str], list[str], dict[int, list[str]]]:
    """What tools/shot.gd said of the cameras' states: {camera index: what its picture showed switched}, each item
    nothing switched so ("kitchen lights off"), every switch with its values and how it starts ("office lights
    on|off=on"), and {camera index: its items nothing switched}."""
    shown: dict[int, str] = {}
    missing: list[str] = []
    switches: list[str] = []
    failed: dict[int, list[str]] = {}
    for line in output.splitlines():
        if line.startswith("SWITCHES "):
            switches = [name for name in line[9:].split(",") if name and STATE_SHOWN.match(name)]
            continue
        kind, _, rest = line.partition(" ")
        index, _, words = rest.partition(" ")
        if kind not in ("STATE", "NOSTATE") or not index.isdigit() or int(index) >= count or not STATE_SHOWN.match(words):
            continue
        if kind == "STATE":
            shown[int(index)] = ", ".join(part for part in words.split(",") if part)
        elif words:
            failed.setdefault(int(index), []).append(words)
            if words not in missing:
                missing.append(words)
    return shown, missing, switches, failed


def place(text: str) -> str:
    """A place camera ('place:<words>[ from <side>][ <n>m]', or its normalized form) normalized, or a PolicyError."""
    body = " ".join(text[6:].replace("\u2019", "'").split())
    if "|" in body:
        parts = [part.strip().lower() for part in body.split("|")]
        if len(parts) != 3:
            raise PolicyError(f"Can't read the place {text!r}. Use 'place:<its name>[ from <side>][ <n>m]'.")
        words, side, metres = parts
    else:
        if not PLACE_SAID.match(body):
            raise PolicyError(f"Can't read the place {text!r}: a place's name is letters, digits, spaces, apostrophes "
                              "and hyphens, then optionally 'from <side>' and a distance like '6m'.")
        match = PLACE_TAIL.match(body.lower())
        words, side, metres = match.group("words"), match.group("side") or "", match.group("metres") or ""
    if side and side not in SIDES:
        raise PolicyError(f"A place is seen from one of: {', '.join(SIDES)} (not {side!r}).")
    if re.search(r"\bfrom\b", words):
        raise PolicyError(f"Say the side last, as 'from west', one of: {', '.join(SIDES)}.")
    if metres:
        if not METRES.match(metres) or not NEAREST_METRES <= float(metres) <= FARTHEST_METRES:
            raise PolicyError(f"A place is seen from {NEAREST_METRES:g} to {FARTHEST_METRES:g} metres away (not {metres}).")
        metres = f"{float(metres):g}"
    if not PLACE_WORDS.match(words) or not re.search(r"[a-z0-9]", words):
        raise PolicyError("A place's name is 2 to 60 letters, digits, spaces, apostrophes or hyphens, like "
                          "'my house front stair' or 'the mailman's jetty'.")
    return f"place:{words}|{side}|{metres}"


def places_from(output: str, count: int) -> tuple[dict[int, str], list[str], list[str]]:
    """What tools/shot.gd said of the place cameras: {camera index: the place found}, the words of each that matched
    no place, and every place's name."""
    found: dict[int, str] = {}
    missing: list[str] = []
    names: list[str] = []
    for line in output.splitlines():
        if line.startswith("PLACES "):
            names = [name for name in line[7:].split(",") if PLACE_NAME.match(name)]
            continue
        kind, _, rest = line.partition(" ")
        index, _, words = rest.partition(" ")
        if kind not in ("PLACE", "NOPLACE") or not index.isdigit() or int(index) >= count or not PLACE_NAME.match(words):
            continue
        if kind == "PLACE":
            found[int(index)] = words
        else:
            missing.append(words)
    return found, missing, names


# Done means seen (DECISIONS 260; the handback's rule 9). Once, an ask to make the office darker took four of the
# Mason's jobs, each "done and checked", and the shelf lights stayed on: the Mason never saw it rendered. An ask about
# something the owner will see (VISIBLE) is looked at after the change's last edit before the run's summary, and the
# outcome says whether it was seen; one that shows only switched (SWITCHED: a light off, blinds down, the evening) is
# seen only in a picture taken in such a state. Words, not pixels: the run's own looks and its SEEN: line decide.
VISIBLE = re.compile(r"\b(?:lights?|lamps?|bulbs?|lit|glow\w*|dark\w*|bright\w*|dim\w*|blinds?|curtains?|shades?|"
                     r"colou?rs?|tint\w*|paint\w*|textures?|materials?|shapes?|looks?|appearance|visible|taller|"
                     r"shorter|wider|widen\w*|narrow\w*|bigger|smaller|thicker|thinner|before and after)\b", re.I)
SWITCHED = re.compile(r"\b(?:toggl\w*|switch\w*|turn\w* (?:on|off)|(?:lights?|lamps?|bulbs?) (?:are |go |goes )?"
                      r"(?:on|off|out)|blinds?|curtains?|night|dusk|evening|sunset)\b", re.I)
SEEN_LINE = re.compile(r"^\s*SEEN:\s*(.+)$", re.I | re.M)
COULDNT = re.compile(r"^(?:couldn['\u2019]?t|could not|can['\u2019]?t|cannot|unseen|didn['\u2019]?t|did not|not seen|"
                     r"no picture)\b", re.I)
VIEWS_UNSWITCHED = "its before-and-after views show the world as it starts, not switched as asked"


def has_state(view: object) -> bool:
    """Whether a view (as the run wrote it, or normalized) ends with a state of the world."""
    return isinstance(view, str) and bool(split_state(view.strip())[1].strip())


def seen_verdict(asked: str, looks: list[dict], work_now: str, summary: str, views: object = None) -> dict:
    """For an ask about something visible, whether the run saw its change: {"seen": "seen" or "couldn't", "how": in
    words, which picture showed it or why none did}; {} for an ask about nothing visible. `looks` are the run's looks
    ({"n", "work" (what the change was when it looked; "" when it changed while the picture was taken), "shown": [each
    picture in words], "switched" (a picture really in another state: Look.switched)}), `work_now` what the change is
    at its end, `summary` the run's words (its SEEN: line), `views` the before-and-after views the owner gets. A
    switched ask is seen in any fresh look with a switched picture, and only when one of those views has a state too."""
    if not VISIBLE.search(asked or ""):
        return {}
    said = SEEN_LINE.findall(summary or "")
    line = " ".join(said[-1].split())[:300] if said else ""
    fresh = [look for look in looks if look.get("work") and look.get("work") == work_now and look.get("shown")]
    if line and COULDNT.match(line):
        return {"seen": "couldn't", "how": line}
    if not fresh:
        return {"seen": "couldn't", "how": "it didn't look at the change after its last edit" if looks
                else "it never looked at the change"}
    look = fresh[-1]
    if SWITCHED.search(asked):
        switched = [each for each in fresh if each.get("switched")]
        if not switched:
            return {"seen": "couldn't", "how": f"look {look['n']} showed the world as it starts, not switched as asked"}
        if views is not None and not any(has_state(view) for view in views or []):
            return {"seen": "couldn't", "how": VIEWS_UNSWITCHED}
        look = switched[-1]
    return {"seen": "seen", "how": line or f"look {look['n']}: " + "; ".join(look["shown"])[:300]}


@dataclass
class Look:
    images: list[Path] = field(default_factory=list)
    labels: list[str] = field(default_factory=list)   # the view each image shows
    missing: list[str] = field(default_factory=list)  # named viewpoints the world doesn't have
    available: list[str] = field(default_factory=list)
    error: str = ""
    places: dict[int, str] = field(default_factory=dict)    # camera index -> the place a place camera found
    places_missing: list[str] = field(default_factory=list)  # the words of each place camera that found none
    place_names: list[str] = field(default_factory=list)     # every place's name
    states: dict[int, str] = field(default_factory=dict)     # camera index -> what its picture showed switched
    states_missing: list[str] = field(default_factory=list)  # each state item nothing switches so
    switches: list[str] = field(default_factory=list)        # every switch, its values, how it starts ("…on|off=on")
    states_failed: dict[int, list[str]] = field(default_factory=dict)  # camera index -> its items nothing switched

    def switched(self, index: int) -> bool:
        """Whether camera `index`'s picture really shows the world switched: every item it asked was switched, and
        something other than the time of day differs from how the world starts (not "lights on" when they start on)."""
        if index in self.states_failed or not self.states.get(index):
            return False
        start = {}
        for entry in self.switches:
            things, _, now = entry.rpartition("=")
            start[things.rpartition(" ")[0]] = now
        for item in self.states[index].split(", "):
            name, _, value = item.rpartition(" ")
            if name in start and start[name] != value:
                return True
        return False


def _plain_jpeg(path: Path, folder: Path) -> bool:
    """A regular file (no link of any kind) directly inside folder, small, and a JPEG."""
    try:
        info = os.lstat(path)
    except OSError:
        return False
    if not os.path.isfile(path) or os.path.islink(path) or info.st_nlink != 1 or info.st_size > MAX_IMAGE_BYTES:
        return False
    if Path(os.path.realpath(path)).parent != Path(os.path.realpath(folder)):
        return False
    with open(path, "rb") as handle:
        return handle.read(3) == JPEG


class Eyes:
    """Real renders (macOS, or Linux with bubblewrap and Wayland; Godot installed). One at a time, shared with
    the checks: same files, same GPU."""

    fake = False

    def __init__(self) -> None:
        self.head_lock = asyncio.Lock()

    async def look(self, root: Path, repo: Path, out: Path, name: str, views: object, bake_first: bool = True) -> Look:
        specs = cameras(views)
        if not sandbox.available():
            return Look(error="Pictures need " + sandbox.missing())
        if sandbox.window_problem():
            return Look(error="No pictures: " + sandbox.window_problem())
        out.mkdir(parents=True, exist_ok=True)
        async with godot_turn():
            if bake_first or not (root / SCENE).exists():
                baking, baked, _ = await bake(root, repo, out, name=f"{name}-bake")
                if not baked:
                    return Look(error="The world did not bake, so there was nothing to photograph:\n"
                                + _excerpt(baking.output))
            godot = await asyncio.to_thread(sandbox.sandboxed_godot)
            prefix = out / name
            # The world as the game opens it (shot.gd --world: offline, everyone held still), so the pictures show what
            # it adds at runtime: the homes' furniture (scripts/nordic/interiors/ is never baked), the forest, the cast.
            # Its saved scene alone showed every room empty, and a run could never see its change inside one.
            result = await sandbox.run(
                [str(godot), "--path", str(root), "--windowed", "--script", "tools/shot.gd", "--",
                 "--window=1280x800", "--world", "--look=none", f"--out={prefix}", "--sheet=none",
                 "--format=jpg", "--max-width=1568", f"--size={FRAME}", "--wait=12", "--seconds=0.6",
                 *(f"--cam={spec}" for spec in specs)],
                cwd=root, out=out, name=f"{name}-render", writable=[root], readable=[repo / "assets" / "external"],
                timeout=RENDER_TIMEOUT, window=True, done_marker="SHOTS DONE")
        look = Look()
        for line in result.output.splitlines():
            if line.startswith("VIEWS "):
                look.available = [view for view in line[6:].split(",") if view]
            elif line.startswith("NOVIEW "):
                look.missing.append(line.split(" ", 2)[-1])
        look.places, look.places_missing, look.place_names = places_from(result.output, len(specs))
        look.states, look.states_missing, look.switches, look.states_failed = states_from(result.output, len(specs))
        for index, spec in enumerate(specs):
            path = Path(f"{prefix}_{index}.jpg")
            if _plain_jpeg(path, out):
                look.images.append(path)
                look.labels.append(spec)
        if not look.images and not look.missing and not look.places_missing:
            look.error = ("The render produced no pictures" + (" before it timed out" if result.timed_out else "")
                          + ".\n" + _excerpt(result.output))
        return look

    async def look_at_commit(self, repo: Path, commit: str, out: Path, name: str, views: object) -> Look:
        """Photograph a commit of the user's repository, e.g. the base a change is compared with."""
        tree = agora_home() / "worktrees" / f"view-{name}-{commit[:12]}"
        await asyncio.to_thread(detached_copy, repo, commit, tree)
        try:
            return await self.look(tree, repo, out, name, views, bake_first=not (tree / SCENE).exists())
        finally:
            await asyncio.to_thread(remove_detached, repo, tree)

    async def look_at_head(self, repo: Path, out: Path, name: str, views: object) -> Look:
        """Photograph the owner's branch as committed, in the Nordic world (Genesis' looks, reach.py). One copy of the
        commit HEAD is at is kept baked between looks, so a look after the first only renders (about half the time);
        it is made and baked again once HEAD moves. Which commit it holds is written outside the copy, which the
        render (world code, in the sandbox) can write to."""
        cameras(views)
        async with self.head_lock:
            commit = await asyncio.to_thread(git, repo, "rev-parse", "HEAD")
            tree = agora_home() / "worktrees" / "view-head"
            stamp = agora_home() / "worktrees" / "view-head.commit"
            fresh = not (stamp.exists() and stamp.read_text(encoding="utf-8").strip() == commit and tree.is_dir())
            if fresh:
                stamp.unlink(missing_ok=True)
                await asyncio.to_thread(detached_copy, repo, commit, tree)
            look = await self.look(tree, repo, out, name, views, bake_first=fresh)
            if fresh and (look.images or look.missing):  # it baked: keep the copy for the next look
                stamp.write_text(commit, encoding="utf-8")
            return look

    async def warm(self, repo: Path) -> None:
        """The first picture after Godot is installed or updated compiles every GPU pipeline (about 100 s).
        Take it once, of the user's own branch, while a task's lead is still reading."""
        if not sandbox.available() or sandbox.window_problem():
            return
        await asyncio.to_thread(sandbox.sandboxed_godot)
        folder = agora_home() / "sandbox"
        source = (folder / "source.txt").read_text()
        stamp = folder / "warm.txt"
        if stamp.exists() and stamp.read_text() == source:
            return
        look = await self.look_at_commit(repo, "HEAD", folder / "warmup", "warm", ["view:Overview"])
        if look.images:
            stamp.write_text(source)


class FakeEyes:
    """For tests and the offline test model: checks the views, takes no pictures, and says so."""

    fake = True

    async def look(self, root: Path, repo: Path, out: Path, name: str, views: object, bake_first: bool = True) -> Look:
        cameras(views)
        await asyncio.sleep(0)
        return Look(error="No pictures: the offline test model does not run Godot.")

    async def look_at_commit(self, repo: Path, commit: str, out: Path, name: str, views: object) -> Look:
        return await self.look(repo, repo, out, name, views)

    async def look_at_head(self, repo: Path, out: Path, name: str, views: object) -> Look:
        return await self.look(repo, repo, out, name, views)

    async def warm(self, repo: Path) -> None:
        return
