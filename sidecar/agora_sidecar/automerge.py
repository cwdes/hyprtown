"""Builder's small world changes go in on their own, then it tells the owner with before-and-after pictures, and one
press (or "Builder, undo that") takes a change back out (DECISIONS 160).

The aim: small world changes go in automatically when all checks pass, and the owner hears about them afterwards,
with before/after pictures, rather than approving each one.

When a run hands its change over (TaskRun.finish -> TaskRunner.request_review), refusal() decides whether it may merge
without asking. All of these, or it asks in Approvals exactly as before:
- the charter: the contractor holds AUTO_MERGE ("Applies its small world changes", data/charter.json) at Do and tell
  me, so Charter.decide() says it acts. At any other level, or without the grant, every merge asks. The grant is the
  owner's (the Permissions page lowers it to Do with my OK, and then nothing merges on its own);
- the checks: the final checks really ran (not the offline test model's stand-in) and every step passed;
- the files: the committed change stays inside what tasks may write: workspace.check_range (WRITABLE's folders and
  suffixes, all of the game's code since DECISIONS 170, less GAME_CODE_OFF_LIMITS, and the world's own Godot tests; no
  DENIED_CODE or DECIDING_CODE call in code that runs in the game, no DENIED_CODE call in its tests, no link; and so
  nothing of the charter, the server, the parts of the game that show or decide permissions or the tests of
  enforcement), which workspace.merge checks once more at the merge itself. A change to the player, its movement or
  the interface goes in on its own like any other, after the world's checks;
- the tests: it edits or deletes nothing an existing world test checks (test_changes(), DECISIONS 163). Builder may
  change a test when the owner's request changes the behaviour it pins down ("let me jump the boardwalk's corners"
  against "the sea stops the player at the boardwalk's edge"), but then it asks, once, and the card says in plain
  words what the test used to check and what it checks now. New tests, and new lines added to a test, merge on their
  own.

Then, once the run has ended (AutoMerger.run):
1. Pictures: the spot the change touched, before (the owner's branch as it is) and after (that branch with exactly
   this change applied, merged_copy), each baked and photographed in the sandbox (eyes.py), saved under
   ~/.agent-agora/runs/<run>/outcome/ and added to the run as a "pictures" result. The cameras come from the files it
   touched and the run's title and brief (picture_plan()), in the world for code it loads; no pictures for docs or
   tools alone, and the report says why.
2. The merge: the task.merge request is filed with the change and its pictures and resolved by the charter
   (decided_by "charter", Charter.resolve), through the same approve_merge as an owner's press: the same exact-commit,
   clean-checkout and range checks, the same post-merge bake. A merge that can't happen now (a different branch,
   GitHub's sync) stays waiting in Approvals with the reason, and the report says so. Uncommitted changes in the
   owner's checkout are their own work in progress, not a reason to ask: the change stays queued, the owner is told
   once that it is waiting for their checkout to be clean, and retry_blocked() (every 30 s and on each job's end,
   server.py) applies it as soon as it is, with the same checks asked again.
3. The telling: the report charter.resolve posts is rewritten as "Builder changed “X” on its own — before/after" and
   carries the run, the pictures and Undo (reports.update); Builder walks over to say so (presence.find_owner(), so an
   unseen find waits in the Missed list).

Undo (undo()): only for a change merged on its own, from the report card, the Work tab or by voice to the contractor
(asks_undo()): one new commit on the owner's branch that puts the change's own files back as they were
(workspace.undo_merge; refused, changing nothing, when later commits touched the same lines), then the world is
rebuilt without it, as after a merge.
"""
from __future__ import annotations

import asyncio
import json
import logging
import re
from datetime import datetime, timezone
from difflib import SequenceMatcher
from pathlib import Path

from . import presence, reports
from . import workspace as ws_module
from .checks import GAME_CODE, changed_paths
from .display_names import also_called
from .eyes import cameras
from .store import agora_home
from .workspace import MergeBlocked, PolicyError

log = logging.getLogger("agora")

# The capability whose level lets a finished change merge without asking (data/charter.json, the owner's grant).
AUTO_MERGE = "world.merge"
MAX_PICTURES = 4  # as many as a run may name (eyes.MAX_VIEWS)
# Where a change is pictured when its run named no views of its own (a fallback: fixed views once showed a
# change to the stairs at the owner's house as the house's front and the lodge path): words in the touched files' names, or in the
# run's title and brief -> a named view: the world's judging views that a baked scene holds (tools/nordic_views.gd).
NORDIC_SPOTS = (
    (("jetty", "jetties", "boat", "mooring", "moorings", "pier", "eider", "eiders"), "view:Jetty"),
    (("workshop", "terminal", "foreman"), "view:ccb_approach"),
    (("hall", "bench", "benches", "plinth", "console", "builder"), "view:Hall"),
    (("falls", "waterfall", "plunge", "pool", "stream"), "view:Falls"),
    (("lodge", "deck", "hearth", "fire", "home", "genesis"), "view:ref_03_lodge_deck"),
    (("post", "mail", "mailman", "stamp"), "view:route_jetty_post"),
    (("arrival", "landing", "boardwalk", "boardwalks", "path", "paths", "stair", "stairs", "junction"),
     "view:vista_junction"),
)
NORDIC_FALLBACK = "view:Overview"
# "Builder, undo that", "undo it please", "take that back", "revert your last change"…: the owner's own words to the
# contractor, matched here, never a model's choice.
_UNDO = re.compile(
    r"^(?:please\W+)?(?:can\s+you\s+|could\s+you\s+)?(?:please\W+)?"
    r"(?:(?:undo|revert|roll\s+back|take\s+back|take\s+out)"
    r"(?:\s+(?:that|it|this|the\s+(?:last\s+)?change|your\s+(?:last\s+)?change|what\s+you\s+(?:just\s+)?did))?"
    r"|(?:take|roll)\s+(?:that|it|this)\s+(?:back|out))"
    r"(?:\W+please)?\W*$", re.I)


def now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


# ---- what a change does to the world's existing tests (DECISIONS 163) ------------------------------------------------

_ASSERT = re.compile(r"^\s*assert\s*\(")
_HUNK = re.compile(r"^@@ -(\d+)(?:,(\d+))? ")
_STRING = re.compile(r"^\"((?:[^\"\\]|\\.)*)\"")
SHOWN_CODE = 160
MAX_TEST_WORDS = 6


def _code(line: str) -> tuple[str, int]:
    """A GDScript line without its comment, and how many brackets it leaves open (strings skipped)."""
    out, depth, quote, index = [], 0, "", 0
    while index < len(line):
        char = line[index]
        if quote and char == "\\":
            out.append(line[index:index + 2])
            index += 2
            continue
        if quote:
            quote = "" if char == quote else quote
        elif char in "\"'":
            quote = char
        elif char == "#":
            break
        elif char in "([{":
            depth += 1
        elif char in ")]}":
            depth -= 1
        out.append(char)
        index += 1
    return "".join(out), depth


def _arguments(code: str) -> tuple[str, str]:
    """assert(condition, "message"): the condition, and the message when it starts with a plain string ("" if not)."""
    inner = code[code.index("(") + 1:]
    inner = inner[:inner.rfind(")")] if ")" in inner else inner
    depth, quote, index = 0, "", 0
    while index < len(inner):
        char = inner[index]
        if quote:
            index += 2 if char == "\\" else 1
            quote = "" if char == quote else quote
            continue
        if char in "\"'":
            quote = char
        elif char in "([{":
            depth += 1
        elif char in ")]}":
            depth -= 1
        elif char == "," and depth == 0:
            message = _STRING.match(inner[index + 1:].strip())
            return inner[:index].strip(), message.group(1).replace('\\"', '"') if message else ""
        index += 1
    return inner.strip(), ""


def assertions(text: str) -> list[dict]:
    """Each assert(...) in a GDScript test: {"start", "end" (its lines, from 1), "code" (whitespace collapsed),
    "condition", "message"}."""
    lines = text.splitlines()
    found, index = [], 0
    while index < len(lines):
        if _ASSERT.match(lines[index]):
            start = index
            code, depth = _code(lines[index])
            while depth > 0 and index + 1 < len(lines):
                index += 1
                more, opened = _code(lines[index])
                code, depth = f"{code} {more}", depth + opened
            code = " ".join(code.split())
            condition, message = _arguments(code)
            found.append({"start": start + 1, "end": index + 1, "code": code, "condition": condition,
                          "message": message})
        index += 1
    return found


def _short(text: str, limit: int) -> str:
    return text if len(text) <= limit else text[: limit - 1].rstrip() + "…"


def _named(item: dict) -> str:
    return _short(item["message"].rstrip("."), 120) or _short(item["condition"], 80)


def _checks(item: dict) -> str:
    return f"`{_short(item['condition'], SHOWN_CODE)}`"


def test_changes(repo: Path, base: str, head: str, who: str = "Builder") -> list[dict]:
    """What the committed change base..head does to the Godot tests that were already there, each as {"file", "kind",
    "words"} (plain words for the owner's card): an assertion it changes ("changed") or deletes ("removed"), existing
    lines it changes around them, the set-up a test checks ("set-up"), lines it adds that end a test before its
    remaining checks ("ends", _around()), and a test file it deletes ("deleted"). Other lines and tests it only adds
    aren't listed: they check more. Blank and comment lines don't count. Not a proof: an added line can still change
    what a later assertion sees, so the owner's review of the diff stays the backstop (DECISIONS 163)."""
    raw = ws_module.git(repo, "diff", "--name-status", "-z", "--no-renames", base, head, "--", ws_module.TESTS, raw=True)
    fields = raw.split("\0")
    found: list[dict] = []
    for status, path in zip(fields[0::2], fields[1::2]):
        if not path.endswith(".gd") or status.startswith("A"):
            continue
        name = Path(path).name
        before = ws_module.git(repo, "show", f"{base}:{path}", raw=True)
        old = assertions(before)
        if status.startswith("D"):
            found.append({"file": path, "kind": "deleted", "words": f"{who} deleted the test file {name}, and with it "
                          f"{len(old)} assertion{'s' if len(old) != 1 else ''}."})
            continue
        after = ws_module.git(repo, "show", f"{head}:{path}", raw=True)
        new = assertions(after)
        reported: list[dict] = []
        matcher = SequenceMatcher(None, [a["code"] for a in old], [a["code"] for a in new], autojunk=False)
        for tag, i1, i2, j1, j2 in matcher.get_opcodes():
            if tag not in ("replace", "delete"):
                continue
            pairs = list(zip(old[i1:i2], new[j1:j2])) if tag == "replace" else []
            for was, now_ in pairs:
                said = (f" and says “{_named(now_)}”" if now_["message"] and now_["message"] != was["message"]
                        else "")
                found.append({"file": path, "kind": "changed", "words": f"{who} changed the test “{_named(was)}” in "
                              f"{name}: it used to check {_checks(was)}, now it checks {_checks(now_)}{said}."})
            for was in old[i1 + len(pairs):i2]:
                found.append({"file": path, "kind": "removed", "words": f"{who} removed the test “{_named(was)}” from "
                              f"{name}: it checked {_checks(was)}."})
            reported += old[i1:i2]
        diff = ws_module.git(repo, *ws_module.DIFF_ADDED, base, head, "--", path, raw=True)
        found += _around(path, name, who, before, after, reported, diff)
    return found


_FUNC = re.compile(r"^(?:static\s+)?func\s+(\w+)")
_PASS = re.compile(r"\bprint\w*\s*\(\s*\"PASS")
_ENDS = re.compile(r"^(?:return\b|.*\bquit\s*\()")


def _around(path: str, name: str, who: str, before: str, after: str, reported: list[dict], diff: str) -> list[dict]:
    """What a change does around a test file's assertions that can weaken them too: existing lines it changes (the
    set-up they check, or an assertion only re-indented, as under a new `if`; not the final PASS line, which new
    checks extend), and lines it adds that end a test before its remaining checks: a return in a function that was
    already there, a quit(), or a second PASS line."""
    old_lines, new_lines = before.splitlines(), after.splitlines()
    told = {line for a in reported for line in range(a["start"], a["end"] + 1)}
    removed, added = [], []
    for line in diff.splitlines():
        hunk = _HUNK.match(line)
        if hunk:
            start, count = int(hunk.group(1)), int(hunk.group(2) if hunk.group(2) is not None else 1)
            removed += range(start, start + count)
            new_side = re.match(r"^@@ -\S+ \+(\d+)(?:,(\d+))? @@", line)
            if new_side:
                start, count = int(new_side.group(1)), int(new_side.group(2) if new_side.group(2) is not None else 1)
                added += range(start, start + count)
    setup = [number for number in removed if number not in told and number <= len(old_lines)
             and old_lines[number - 1].strip() and not old_lines[number - 1].strip().startswith("#")
             and not _PASS.search(old_lines[number - 1])]
    functions = {match.group(1) for line in old_lines if (match := _FUNC.match(line))}
    passes = sum(1 for line in new_lines if _PASS.search(line)) > sum(1 for line in old_lines if _PASS.search(line))
    ends, inside, added = [], "", set(added)
    for number, line in enumerate(new_lines, 1):
        match = _FUNC.match(line)
        inside = match.group(1) if match else inside
        text = line.strip()
        ending = bool(_ENDS.match(text)) and (inside in functions or "quit" in text)
        if number in added and (ending or (passes and bool(_PASS.search(text)))):
            ends.append(text)
    found = []
    if setup:
        found.append({"file": path, "kind": "set-up", "words": f"{who} also changed {len(setup)} existing "
                      f"line{'s' if len(setup) != 1 else ''} of {name} around its assertions (what they check is set "
                      "up there)."})
    if ends:
        found.append({"file": path, "kind": "ends", "words": f"{who} added {len(ends)} line{'s' if len(ends) != 1 else ''} "
                      f"to {name} that can end a test before its remaining checks run (`{_short(ends[0], 80)}`)."})
    return found


def test_change_words(changes: list[dict]) -> list[str]:
    """The card's lines: at most MAX_TEST_WORDS, then how many more."""
    words = [change["words"] for change in changes[:MAX_TEST_WORDS]]
    if len(changes) > MAX_TEST_WORDS:
        words.append(f"… and {len(changes) - MAX_TEST_WORDS} more changes to existing tests.")
    return words


def refusal(charter, contractor, repo: Path, review: dict, job: str = "") -> str:
    """"" when this reviewed change may merge without asking; else why it asks, in plain words. `job`: the job the run
    is a step of, whose card may grant “Applies its small world changes” for its life (Charter.job_grant)."""
    if contractor is None or charter.decide(contractor, AUTO_MERGE, job=job).outcome != "act":
        return "its merges ask you (its “Applies its small world changes” isn't at Do and tell me)"
    checks = review.get("checks") if isinstance(review.get("checks"), dict) else {}
    steps = [step for step in checks.get("steps") or [] if isinstance(step, dict)]
    if checks.get("fake") or not steps:
        return "the checks didn't really run"
    # A step that failed only as it already did on the base commit (checks.Baseline, DECISIONS 217) is not this change's.
    if not checks.get("passed") or not all(step.get("passed") or step.get("on_main") for step in steps):
        return "a check didn't pass"
    if not review.get("base") or not review.get("sha"):
        return "the change has no commit to merge"
    try:
        problems = ws_module.check_range(repo, review["base"], review["sha"])
    except Exception as error:  # git can't say: ask
        return f"its files couldn't be checked ({error})"
    if problems:
        return "it touches files outside the world's own: " + ", ".join(problems[:5])
    try:
        changed = test_changes(repo, review["base"], review["sha"])
    except Exception as error:  # git can't say: ask
        return f"its tests couldn't be compared ({error})"
    if changed:
        return f"it changes what an existing test checks ({len(changed)} change{'s' if len(changed) != 1 else ''})"
    return ""


def _words(text: str) -> set[str]:
    return set(re.findall(r"[a-z]+", text.lower().replace("_", " ")))


def _spots(words: set[str], spots: tuple) -> list[str]:
    return [view for keys, view in spots if words.intersection(keys)]


def picture_plan(paths: list[str], text: str = "", named: object = None) -> tuple[str, list[str]]:
    """The world to picture a change in and its views (at most MAX_PICTURES): ("", []) when it touches no code the world
    loads. The views the contractor named for its review first, any kind (its own cameras and places frame what it
    changed: it has seen them), then a new building's own views; only when it named none, views from the files' names,
    then the run's title and brief, else an overview."""
    # The Mason's new buildings (DECISIONS 187): pictured from their own views first, outside and in.
    built = [view for path in paths if ws_module.mason_art(path)
             for view in (f"view:building_{Path(path).stem}", f"view:inside_{Path(path).stem}")]
    if built or any(ws_module.blender_script(path) for path in paths) or any(path.startswith(GAME_CODE) for path in paths):
        world = "nordic"
    else:
        return "", []
    spots, fallback = NORDIC_SPOTS, NORDIC_FALLBACK
    try:
        own = cameras(named) if named else []
    except PolicyError:
        own = []
    names = " ".join(Path(path).stem for path in paths if path.startswith(GAME_CODE))
    views = own + built + ([] if own else _spots(_words(names), spots) + _spots(_words(text), spots))
    chosen: list[str] = []
    for view in views:
        if view not in chosen:
            chosen.append(view)
    return world, (chosen or [fallback])[:MAX_PICTURES]


def switched_pair(before, after, index: int) -> dict:
    """What a before-and-after pair of views[index] showed switched ("state"), and the before's when it differs (the
    switch the change adds wasn't there before it)."""
    after_state = after.states.get(index, "")
    before_state = before.states.get(index, "")
    if not after_state and not before_state:
        return {}
    return {"state": after_state, **({"before_state": before_state} if before_state != after_state else {})}


def asks_undo(text: object, name: str = "Mason") -> bool:
    """Whether the owner's words to this contractor ask it to undo what it just did: "Mason, undo that" (or by its
    former name, "Builder, undo that")."""
    if not isinstance(text, str) or len(text) > 120:
        return False
    words = re.sub(r"^\W*(?:(?:hey|ok|okay|so)\W+)?", "", text.strip(), flags=re.I)
    called = "|".join(re.escape(n) for n in (name, *also_called(name)))
    words = re.sub(rf"^(?:the\s+)?(?:{called})\W+", "", words, flags=re.I)
    return bool(_UNDO.match(words))


DIRTY = "uncommitted changes"  # workspace.merge's MergeBlocked for a checkout with uncommitted work


def checkout_clean(repo) -> bool:
    """Whether the owner's checkout has no uncommitted changes to tracked files (what workspace.merge refuses)."""
    try:
        return not ws_module.git(Path(repo), "status", "--porcelain", "--untracked-files=no")
    except Exception:  # git can't say: not now
        return False


def blocked_by_dirt(charter, kind: str) -> list[dict]:
    """The merges filed to go in on their own (payload "auto") that wait only because the checkout wasn't clean."""
    return [a for a in charter.approvals() if a["kind"] == kind and a["status"] == "pending"
            and isinstance(a.get("payload"), dict) and a["payload"].get("auto") and DIRTY in str(a.get("error", ""))]


def _one_line(text: object, limit: int) -> str:
    words = " ".join(str(text or "").split())
    return words if len(words) <= limit else words[: limit - 1].rstrip() + "…"


class AutoMerger:
    """The runner's half of merging on its own: pictures, the charter's merge, the telling and Undo."""

    def __init__(self, runner):
        self.runner = runner
        self.lock = asyncio.Lock()  # one merge or undo at a time: they move the owner's branch

    # ---- merging on its own --------------------------------------------------------------------------------------

    def refusal(self, contractor, review: dict, run: dict | None = None) -> str:
        charter = self.runner.charter
        return refusal(charter, contractor, self.runner.repo, review, job=charter.step_job((run or {}).get("approval_id")))

    async def run(self, run_id: str) -> None:
        try:
            async with self.lock:
                await self._run(run_id)
        except Exception:  # the change still waits: file it for the owner rather than lose it
            log.exception("merging run %s on its own failed", run_id)
            run = self.runner.runs.snapshots.get(run_id) or {}
            contractor = self.runner.charter.get(str(run.get("contractor_id", "")))
            filed = any(a["kind"] == "task.merge" and a["payload"].get("run_id") == run_id
                        for a in self.runner.charter.approvals())
            if contractor and run.get("review") and not filed and not run.get("merge"):
                self.runner.charter.request_merge(contractor, {"run_id": run_id, "title": run["title"],
                                                               **run["review"]})
                await self.runner.on_approvals()

    async def _run(self, run_id: str) -> None:
        runner = self.runner
        run = runner.runs.snapshots[run_id]
        review = run["review"]
        contractor = runner.charter.get(run["contractor_id"])
        name = contractor.name if contractor else run["contractor_id"]
        pictures = await self.pictures(run, review)
        payload = {"run_id": run_id, "title": run["title"], **review, "auto": True}
        if pictures["pairs"]:
            payload["pictures"] = pictures
        approval = runner.charter.request_merge(contractor, payload)
        # Asked again now: the owner may have lowered the level, or the checkout moved, while the pictures were taken.
        why = self.refusal(runner.charter.get(run["contractor_id"]), review, run)
        if why:
            log.info("run %s asks after all: %s", run_id, why)
            await runner.on_approvals()
            return
        approval = runner.charter.resolve(approval["id"], "approve", decided_by="charter")
        title = _one_line(run["title"], 80)
        if approval["status"] != "approved":
            waits = approval["status"] == "pending"
            if waits and DIRTY in str(approval.get("error", "")):  # told once; retry_blocked() applies it later
                reports.post(run["contractor_id"], AUTO_MERGE,
                             f"{name} has “{title}” ready to go into your world on its own, but your checkout has "
                             "uncommitted changes, so it's waiting for your checkout to be clean: it goes in as soon "
                             "as you commit or stash them.", approval_id=approval["id"])
                await runner.on_approvals()
                return
            reports.post(run["contractor_id"], AUTO_MERGE,
                         f"{name} couldn't apply “{title}” on its own: {_one_line(approval.get('error'), 300)}"
                         + (" It waits for you in Approvals." if waits else ""), approval_id=approval["id"])
            await runner.on_approvals()
            return
        await self.told(run, approval, pictures)

    async def retry_blocked(self) -> int:
        """Changes queued to go in on their own while the owner's checkout had uncommitted work: applied now if it is
        clean, each with the same checks asked again (refusal()). Returns how many went in."""
        runner = self.runner
        waiting = blocked_by_dirt(runner.charter, "task.merge")
        if not waiting or not await asyncio.to_thread(checkout_clean, runner.repo):
            return 0
        applied = 0
        async with self.lock:
            for approval in waiting:
                run = runner.runs.snapshots.get(str(approval["payload"].get("run_id", "")))
                if not run or not run.get("review") or (run.get("merge") or {}).get("status") == "merged":
                    continue
                if self.refusal(runner.charter.get(run["contractor_id"]), run["review"]):
                    continue  # it asks after all: the owner's card stays
                approval = runner.charter.resolve(approval["id"], "approve", decided_by="charter")
                if approval["status"] == "approved":
                    applied += 1
                    await self.told(run, approval, approval["payload"].get("pictures")
                                    or {"pairs": [], "note": "", "world": "", "artifact_id": ""})
        if applied:
            await runner.on_approvals()
        return applied

    async def told(self, run: dict, approval: dict, pictures: dict) -> None:
        """The report and the walk for a change that went in on its own."""
        runner = self.runner
        run_id = run["id"]
        review = run["review"]
        contractor = runner.charter.get(run["contractor_id"])
        name = contractor.name if contractor else run["contractor_id"]
        title = _one_line(run["title"], 80)
        stat = review.get("stat") or {}
        files = len(stat.get("files") or [])
        seen = (f" {pictures['note']}" if pictures.get("note") else "")
        text = (f"{name} changed “{title}” on its own — before/after: every check passed and it changed only the "
                f"world's own files ({files} file{'s' if files != 1 else ''}, +{stat.get('added', 0)} "
                f"−{stat.get('removed', 0)}).{seen} Undo puts it back.")
        report_id = approval.get("report_id") or reports.post(run["contractor_id"], AUTO_MERGE, text,
                                                              approval_id=approval["id"])
        reports.update(report_id, text=text, run_id=run_id, pictures=pictures,
                       undo={"state": "available", "detail": ""})
        await runner.on_approvals()
        # A job's run: its job brings the outcome once, after its check (jobs.deliver: "applied its change on its own
        # (commit …); Undo is on the Jobs board"), so no second walk-over (16 Oct: two from the Mason six seconds apart).
        if contractor is not None and not runner.charter.step_job(run.get("approval_id")):
            try:
                line = (f"I put “{_one_line(run['title'], 70)}” into your world on my own. Before-and-after pictures "
                        "are on its card; say “undo that” to take it out.")
                presence.find_owner(contractor.id, line, {"kind": "run", "id": run_id}, source="automerge", ref=run_id,
                                    phone={"title": line, "body": "", "undo": run_id, "run": run_id})
            except Exception:  # telling is best effort: the report is in the inbox either way
                log.exception("finding the owner about run %s failed", run_id)

    async def pictures(self, run: dict, review: dict) -> dict:
        """The spot the change touched, before and after, in the world it shows in. Returns {"world", "artifact_id",
        "pairs": [{"view", "before", "after", and "state" and "before_state" for a view in another state}] (paths
        inside the run's folder), "note"} (note: why there are none)."""
        runner = self.runner
        out = {"world": "", "artifact_id": "", "pairs": [], "note": ""}
        paths = await asyncio.to_thread(changed_paths, runner.repo, review["base"], review["sha"]) or []
        world, views = picture_plan(paths, f"{run.get('title', '')}\n{run.get('brief', '')}", review.get("views"))
        out["world"] = world
        if not world:
            out["note"] = "It changed no code a world loads (only docs or tools), so there was nothing to picture."
            return out
        if runner.eyes.fake:
            out["note"] = "No pictures: the offline test model does not run Godot."
            return out
        folder = agora_home() / "runs" / run["id"]
        shots = folder / "outcome"
        tree = agora_home() / "worktrees" / f"outcome-{run['id']}"
        try:
            # After: the owner's branch with exactly this change applied, as merging leaves it. Before: the branch now.
            await asyncio.to_thread(ws_module.merged_copy, runner.repo, review["base"], review["sha"], tree)
            try:
                after = await runner.eyes.look(tree, runner.repo, shots, "after", views, bake_first=True)
            finally:
                await asyncio.to_thread(ws_module.remove_detached, runner.repo, tree)
            before = await runner.eyes.look_at_commit(runner.repo, "HEAD", shots, "before", views)
        except Exception as error:  # pictures are how the owner sees it, never a reason not to merge
            log.exception("before-and-after pictures for run %s failed", run["id"])
            out["note"] = f"No pictures: {error}"
            return out

        def picture(look, spec: str) -> str:
            return str(look.images[look.labels.index(spec)].relative_to(folder)) if spec in look.labels else ""

        # A view with a state (DECISIONS 260: "place:lodge office|||lights off") is the same state and place before and
        # after; each pair says what its pictures showed switched, and the before's when the switch is the change's own.
        out["pairs"] = [{"view": spec, "before": picture(before, spec), "after": picture(after, spec),
                         **switched_pair(before, after, index)}
                        for index, spec in enumerate(views) if spec in after.labels]
        if not out["pairs"]:
            out["note"] = "No pictures: " + _one_line(after.error or before.error or (
                "no such viewpoint: " + ", ".join(after.missing) if after.missing else "nothing rendered"), 200)
            return out
        artifact = f"{run['id']}-a{len(run.get('artifacts', [])) + 1}"
        await runner.runs.emit(run, {"type": "artifact.created", "id": artifact, "helper_id": "", "kind": "pictures",
                                     "title": "Before and after (applied on its own)",
                                     "body": json.dumps({"pairs": out["pairs"], "world": world})})
        out["artifact_id"] = artifact
        return out

    # ---- undo ----------------------------------------------------------------------------------------------------

    def latest(self, contractor_id: str) -> dict | None:
        """The contractor's newest change merged on its own that is still in (not undone)."""
        runs = [run for run in self.runner.runs.snapshots.values()
                if run.get("contractor_id") == contractor_id and run.get("source") == "task"
                and (run.get("merge") or {}).get("auto")]
        runs.sort(key=lambda run: str(run.get("finished_at") or run.get("started_at") or ""))
        return runs[-1] if runs and runs[-1]["merge"].get("status") == "merged" else None

    async def by_words(self, contractor, text: str) -> str | None:
        """The owner said "undo that" to this contractor: undo its newest change merged on its own and return what it
        says back (fixed words from the record); None when that isn't what was said or there is nothing to undo."""
        if contractor is None or not asks_undo(text, contractor.name):
            return None
        run = self.latest(contractor.id)
        if run is None:
            return None
        try:
            await self.undo(run["id"], by="voice")
        except PolicyError as error:
            return f"I couldn't undo “{_one_line(run['title'], 70)}”: {error}"
        return (f"Undone: “{_one_line(run['title'], 70)}” is out of your branch again (a new commit puts its files back "
                "as they were), and I'm rebuilding the world without it.")

    async def undo(self, run_id: str, by: str = "you") -> dict:
        """Take a change merged on its own back out (PolicyError, with why, when it can't). Returns the run's merge."""
        async with self.lock:
            return await self._undo(run_id, by)

    async def _undo(self, run_id: str, by: str) -> dict:
        runner = self.runner
        run = runner.runs.snapshots.get(run_id) or {}
        merge = dict(run.get("merge") or {})
        if not merge.get("auto"):
            raise PolicyError("Only a change merged on its own has Undo; ask the Mason to take anything else out.")
        if merge.get("status") == "undone":
            raise PolicyError("That change is already undone.")
        if merge.get("status") != "merged" or not merge.get("before") or not merge.get("sha"):
            raise PolicyError("That change isn't merged, so there is nothing to undo.")
        if merge.get("baking"):
            raise PolicyError("The world is still being built with it; press Undo again in a moment.")
        if runner.publisher is not None and runner.publisher.busy == "syncing":
            raise PolicyError("Merging GitHub's changes first; press Undo again in a moment.")
        review = run.get("review") or {}
        paths = await asyncio.to_thread(changed_paths, runner.repo, review.get("base", ""), review.get("sha", ""))
        if not paths:
            raise PolicyError("Which files that change touched can't be told any more, so it can't be undone here.")
        contractor = runner.charter.get(run.get("contractor_id", ""))
        who = contractor.name if contractor else "Mason"
        try:
            result = await asyncio.to_thread(ws_module.undo_merge, runner.repo, merge["before"], merge["sha"], paths,
                                             run.get("title", ""), who)
        except MergeBlocked:
            raise
        except ws_module.subprocess.CalledProcessError as error:
            log.warning("undoing %s: git failed (%s)", run_id, error)
            raise PolicyError("Git was busy with this repository, so nothing changed. Press Undo again in a "
                              "moment.") from None
        merge.update(status="undone", baking=True, baked=False, undo={"sha": result["sha"], "by": by, "at": now()},
                     detail=f"Undone: a new commit on {result['into']} puts its files back as they were. Building the "
                            "world without it…")
        await runner.runs.emit(run, {"type": "run.merge", "merge": merge})
        self._report(run_id, "undone", f"You undid it ({'by voice' if by == 'voice' else 'Undo'}); a new commit puts "
                                       "its files back as they were.")
        await runner.on_approvals()
        asyncio.get_running_loop().create_task(self._rebake(run, merge, result["sha"]))
        return merge

    async def _rebake(self, run: dict, merge: dict, sha: str) -> None:
        runner = self.runner
        try:
            bake = await runner.checks.bake_into(runner.repo, sha, agora_home() / "runs" / run["id"] / "undone")
        except Exception as error:
            log.exception("baking the world after an undo failed")
            bake = {"ran": True, "baked": False, "summary": str(error)}
        if bake["baked"]:
            detail = "Undone: its files are back as they were, and your world can load it without the change."
        elif not bake["ran"]:
            detail = f"Undone: its files are back as they were. The world was not rebuilt ({bake['summary']}); bake it " \
                     "yourself to see it."
        else:
            detail = f"Undone, but the world did not bake without it: {bake['summary'][:400]}"
        await runner.runs.emit(run, {"type": "run.merge", "merge": {**merge, "baking": False, "baked": bake["baked"],
                                                                     "detail": detail}})

    @staticmethod
    def _report(run_id: str, state: str, words: str) -> None:
        for item in reports.recent(reports.KEEP):
            if item.get("run_id") == run_id:
                text = str(item.get("text", ""))
                text = text.replace(" Undo puts it back.", "")
                reports.update(item["id"], text=f"{text} {words}", undo={"state": state, "detail": words})
                return
