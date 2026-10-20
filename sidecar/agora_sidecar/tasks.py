"""Real work: a contractor leads a task, delegates to helpers who edit a private copy of the
repository, runs the checks, and asks the user to review the result before anything merges.

    Builder, in conversation, calls propose_task  ->  Approvals: "task.start" (shows the budget)
    -> approved: a TaskRun on its own git worktree and branch (workspace.py)
       lead loop: read, share a plan, delegate to helpers (in parallel, one per bench),
                  review their edits, run the sandboxed checks (checks.py), finish
    -> finish: final checks, one commit, "Change" and "Checks" results on the table
    -> Approvals: "task.merge", bound to that commit  ->  approved: merged into the user's branch.

Everything the world shows comes from run events emitted as the work happens: a helper's sign
says "working: Editing scripts/nordic/boardwalks.gd" because it just called edit_file on that file.
Spending is capped: once the approved budget is used, the run makes no further API calls.
"""
from __future__ import annotations

import asyncio
import base64
import hashlib
import json
import os
import re
from dataclasses import dataclass, field
from pathlib import Path
from typing import Awaitable, Callable

import anthropic

from . import budgets
from .automerge import AutoMerger, switched_pair  # Builder's small world changes merged on its own (DECISIONS 160)
from . import blender  # the Mason's buildings, built in the sandbox (DECISIONS 187)
from .automerge import test_change_words, test_changes  # a change to what a test checks asks (DECISIONS 163)
from . import reports
from . import checks as checks_module
from . import claude_code
from . import credentials
from . import sandbox
from . import workspace as ws_module
from .agent import BINDING_BETA, FALLBACK_BETA, MODEL, NO_CREDIT, THINKING, api_error_text, dump
from .charter import CHANGE, DELEGATE, Charter, Contractor, ProposalError, RetryLater, now
from .checks import CANT_CHECK, Checks, FakeChecks, cannot_run, failure_reason, on_main_text, review_steps, shown_path, \
    summary_text
from .concurrency import godot_turn, max_parallel
from .eyes import MAX_VIEWS, Eyes, FakeEyes, Look, cameras, seen_verdict
from .runs import Runs, speed
from .charter import ASK  # questions up the chart (questions.py); its own line, clear of other tracks' imports
from .spend import PRICES, UNKNOWN_PRICE, USAGE_KEYS, cost  # noqa: F401 (prices live in spend.py; kept here too)
from .store import agora_home
from .workspace import PolicyError, Workspace

EFFORT = os.environ.get("AGORA_TASK_EFFORT", "high")
MAX_TOKENS = 32000
LEAD_ROUNDS = 40
HELPER_ROUNDS = 30
MAX_HELPERS = 6
MAX_FINISH_ATTEMPTS = 3
WARN_AT = 0.8
PREVIEW_TIMEOUT = 1800.0
Emit = Callable[[dict], Awaitable[None]]


class BudgetExceeded(Exception):
    pass


class Budget:
    def __init__(self, limit_usd: float):
        self.limit = limit_usd
        self.spent = 0.0
        self.calls = 0
        self.tokens = {key: 0 for key in USAGE_KEYS}

    def check(self) -> None:
        if self.spent >= self.limit:
            raise BudgetExceeded(f"The task's budget of ${self.limit:.2f} is used up (${self.spent:.2f}).")

    def add(self, model: str, usage: dict) -> None:
        self.calls += 1
        self.spent += cost(model, usage)
        for key in USAGE_KEYS:
            self.tokens[key] += int(usage.get(key) or 0)

    @property
    def nearly(self) -> bool:
        return self.spent >= WARN_AT * self.limit

    def snapshot(self) -> dict:
        return {"spent_usd": round(self.spent, 4), "limit_usd": self.limit, "calls": self.calls,
                "tokens": sum(self.tokens.values()), "output_tokens": self.tokens["output_tokens"]}


@dataclass
class Reply:
    content: list[dict]
    stop_reason: str
    usage: dict
    model: str


class ClaudeTaskModel:
    """One streamed request per step. Adaptive thinking, the task effort, prompt caching on the
    stable system prefix plus the growing conversation, and server-side refusal fallbacks."""

    def __init__(self, model: str = MODEL, client: anthropic.AsyncAnthropic | None = None):
        self.model = model
        self.client = client or anthropic.AsyncAnthropic(api_key=credentials.api_key())

    async def respond(self, agent_id: str, system: list[dict], tools: list[dict], messages: list[dict]) -> Reply:
        request = dict(model=self.model, max_tokens=MAX_TOKENS, system=system, tools=tools, messages=messages,
                       thinking=THINKING, output_config={"effort": EFFORT},
                       cache_control={"type": "ephemeral"}, betas=[FALLBACK_BETA, BINDING_BETA], fallbacks="default")
        for attempt in range(3):
            try:
                async with self.client.beta.messages.stream(**request) as stream:
                    message = await stream.get_final_message()
                break
            except ValueError:
                # Tool input JSON the SDK could not parse at all; there is no block to answer, so re-issue.
                if attempt == 2:
                    raise
        usage = message.usage.model_dump() if message.usage else {}
        return Reply(dump(message.content), message.stop_reason or "end_turn",
                     {key: int(usage.get(key) or 0) for key in USAGE_KEYS}, message.model or self.model)


# ---- tools ------------------------------------------------------------------------------

def _tool(name: str, description: str, properties: dict, required: list[str]) -> dict:
    """Task tools leave eager input streaming off: nothing watches their inputs stream, and the API's
    buffering validates each input, so a malformed stream can never silently truncate a file a
    helper writes."""
    return {"name": name, "description": description,
            "input_schema": {"type": "object", "properties": properties, "required": required}}


PATH = {"type": "string", "description": "Relative to the repository root, e.g. scripts/nordic/boardwalks.gd"}
VIEWS = {"type": "array", "items": {"type": "string"}, "maxItems": MAX_VIEWS,
         "description": "Named viewpoints like 'view:Overview', or cameras like '0.5,1.7,11 > 0,1,-2 @60' "
                        "(where it stands > what it looks at, metres, y up, ground at 0; optional field of view)."}
READ_TOOLS = [
    _tool("list_files", "List files in the repository (optionally under a folder, optionally filtered by a regular "
          "expression on the path). Use it to find where things live before reading.",
          {"path": {**PATH, "description": "Folder to list, e.g. scripts/nordic. Default: the whole repository."},
           "pattern": {"type": "string", "description": "Optional regular expression matched against paths."}}, []),
    _tool("read_file", "Read a text file with line numbers. Long files come in pages: pass offset to continue.",
          {"path": PATH, "offset": {"type": "integer", "description": "First line to read (1-based)."},
           "limit": {"type": "integer", "description": "Lines to read (default 400)."}}, ["path"]),
    _tool("search", "Search text files for a regular expression; returns file:line: text for each match.",
          {"pattern": {"type": "string"}, "path": {**PATH, "description": "Folder to search. Default: everything."}},
          ["pattern"]),
]
WRITE_TOOLS = [
    _tool("edit_file", "Replace exact text in a file. old_text must match the file exactly (copy it from read_file, "
          "without the line numbers) and be unique unless replace_all is true. Prefer this for changes to existing files.",
          {"path": PATH, "old_text": {"type": "string"}, "new_text": {"type": "string"},
           "replace_all": {"type": "boolean"}}, ["path", "old_text", "new_text"]),
    _tool("write_file", "Create a file or replace its whole content. Use for new files; use edit_file for changes.",
          {"path": PATH, "content": {"type": "string", "description": "The complete file."}}, ["path", "content"]),
]
LEAD_TOOLS = READ_TOOLS + [
    _tool("share_plan", "Share your plan with the user: a few short lines. It appears on the results table in the "
          "world. Call it once, before delegating.", {"plan": {"type": "string"}}, ["plan"]),
    _tool("delegate", "Send a helper to a bench to do one self-contained piece of the work. It sees only your brief "
          "and the repository, so include the files, the exact change, the constraints and what to report back. "
          "Call it several times in one reply to run helpers in parallel on different files. Returns the helper's report.",
          {"name": {"type": "string", "description": "A short name for the helper, e.g. Mason, Glazier, Surveyor."},
           "brief": {"type": "string", "description": "Complete instructions for the helper."}}, ["name", "brief"]),
    _tool("run_checks", "Bake the world, run the smoke test and walk the player between the world's landmarks (the walk "
          "probe) on the current state of the change, in a sandbox; it takes one to five minutes. Call it after the helpers "
          "finish; fix failures by delegating again.", {}, []),
    _tool("look", "See your private copy of the world: your changed Blender scripts are built (in the sandbox), the "
          "world is baked, then photographed in a sandbox from each view, and the pictures come back to you. Use it to "
          "check anything visual (placement, scale, colour, what a camera actually sees) before you finish. It waits "
          "for busy helpers; a look takes a minute or so.",
          {"views": {**VIEWS, "description": f"1 to {MAX_VIEWS} views. " + VIEWS["description"]
                     + " Also 'view:plot_<n>' (a plot of Layout.PLOTS), 'view:building_<name>' "
                       "and 'view:inside_<name>' (any building in Layout.BUILDINGS, yours included)."},
           "blender_preview": {"type": "boolean", "description": "Also a Blender (Cycles) render of each building whose "
                               "script you changed, alone, from its MODELS entry's 'preview' camera."}}, ["views"]),
    _tool("finish", "Hand the change to the user for review. Runs the checks again, commits, and puts the change "
          "and the check results on the table. If the checks fail it tells you why and you can fix and call it again.",
          {"summary": {"type": "string", "description": "For the user: what changed, why, and anything to look at. "
                       "Plain text, a few sentences."},
           "views": {**VIEWS, "description": "Views for the user's review: each is shown before and after your "
                     "change, side by side. Pick the ones that show it best. Default: the views of your last look. "
                     + VIEWS["description"]}}, ["summary"]),
]
HELPER_TOOLS = READ_TOOLS + WRITE_TOOLS
ASK_TOOL = _tool("ask_genesis", "Ask Genesis, who you report to, about something you can't settle from the brief or the "
                 "repository: a preference or decision that is the user's, something only they know, or something they "
                 "may have told another contractor (you never ask other contractors yourself; Genesis may ask one for "
                 "you). Genesis answers, brings it to the user, or tells you to use your judgment. Your run waits, "
                 "spending nothing, until the answer comes (up to 30 minutes). Ask one question at a time, and don't "
                 "call run_checks or finish in the same step. Offer up to 3 short options when the answer is a choice. "
                 "At most 3 questions per task; otherwise decide and say what you assumed in your summary.",
                 {"question": {"type": "string"},
                  "options": {"type": "array", "items": {"type": "string"}, "maxItems": 3,
                              "description": "Up to 3 short answers the user can pick with one tap."}}, ["question"])
WAIT_FOR_ANSWER = ("run_checks", "finish")


def lead_tools_for(contractor: Contractor, charter: Charter) -> list[dict]:
    """The lead's tools: ask_genesis only while the charter grants genesis.ask as "allow" (and it is built)."""
    return LEAD_TOOLS + ([ASK_TOOL] if charter.active(contractor, ASK) == "allow" else [])

WRITABLE_TEXT = ", ".join(ws_module.WRITABLE)
RUNS_IN_GAME_TEXT = ", ".join(ws_module.RUNS_IN_GAME)
OFF_LIMITS_TEXT = ", ".join(sorted(ws_module.TESTS_OFF_LIMITS))
GAME_OFF_LIMITS_TEXT = ", ".join(sorted(ws_module.GAME_CODE_OFF_LIMITS))
TESTS_RULE = claude_code.TESTS_RULE  # when a task may change a test (DECISIONS 163), the same in both engines
BUILDINGS_RULE = claude_code.BUILDINGS_RULE  # new buildings (DECISIONS 187), the same in both engines
SEEN_RULE = claude_code.SEEN_RULE  # done means seen (DECISIONS 260), the same in both engines


# The world's plan, as code: every island, place, boardwalk, plot and stair, with its coordinates.
LAYOUT = "scripts/nordic/layout.gd"


def lead_system(contractor: Contractor, ws: Workspace, budget: Budget, benches: int, fake: bool,
                can_ask: bool = False) -> list[dict]:
    # From the base commit, not the worktree: code that ran in the sandbox could have left a link there.
    layout = ws.base_text(LAYOUT)
    text = f"""You are {contractor.name}, {contractor.role}, in Hyprtown: a spatial world on the user's computer where \
contractors do real work. The user approved a task for you. You lead it: plan, delegate the editing to helpers, review \
their work, run the checks and hand the finished change to the user for review.

<persona>
{contractor.persona}
</persona>

How this works:
- The project is a Godot 4.7 game written in GDScript (Forward+). You work in a private copy of the repository on \
branch {ws.branch}. Nothing reaches the user's world until they review and approve your finished change.
- You can read (list_files, read_file, search) but not write. Helpers do the editing: delegate gives one helper one \
self-contained job. Up to {benches} helpers work at once at the benches beside your workshop; call delegate several \
times in one reply to run them in parallel, each on different files. A helper sees only its brief and the repository.
- First read what you need and share_plan (a few lines; the user sees it on the results table).
- When the helpers are done, read what they changed, then run_checks: in a sandbox it bakes the world, runs the smoke \
test, then walks the player's capsule between the world's landmarks, stairs included (tools/walk_probe.gd), and fails \
if one can't be reached, saying where the player got stuck (the world is baked from scripts/nordic/ and smoke-tested by \
tests/nordic_test.gd). The landmarks are fixed, so keep every one reachable. World changes only take effect through the bake. Its report includes what the world's \
scripts printed while baking.
- look(views) shows you pictures of your private copy as the world would load it. You can see; your helpers cannot, \
so check anything visual yourself before finishing, and brief a fix if a picture shows a problem. A view can end with \
the world switched, "place:lodge office | lights off, blinds down" or "| dusk", to see a change that shows only then.
- {SEEN_RULE}
{"- If you need a decision only the user can make, or something they may have told another contractor, ask_genesis once, clearly, with a few options; the run waits for the answer. Otherwise decide and say what you assumed in your summary." + chr(10) if can_ask else ""}- End with finish(summary, views). It runs the checks again, commits, and photographs each view before and after \
your change for the user's review. If the checks fail, fix the problem and call it again.
Rules the tools enforce: only .gd, .gdshader, .md and .txt files under {WRITABLE_TEXT} can change (all of the game's \
code, the player, its movement and the interface included, except {GAME_OFF_LIMITS_TEXT}: what shows or decides \
permissions and approvals, the connection to the Hyprtown server, what starts it or loads merged code, the owner's browser \
and microphone), and the world's Godot tests (tests/*.gd, except {OFF_LIMITS_TEXT}). The charter, the Hyprtown server and its tests, tools/run_tests.sh, \
the seed and project settings cannot, so do not plan changes to them; if the task needs them, say so in your summary \
instead. {TESTS_RULE} {BUILDINGS_RULE} What must react while the user plays (a door that opens as someone walks up) is a \
runtime behavior in scripts/behaviors/ (see its README.md): the baked world holds no scripts. Code under \
{RUNS_IN_GAME_TEXT} may not run programs, reach the network, read or write files beyond \
the project's resources, read the environment, reach classes by name or make code from text, nor make the owner's \
decisions through the game's connection to the server (approving, Undo, permissions, the phone, publishing, answering \
for them, an agent's caps or models); a commit that adds such a call is refused.
Keep the change focused on the task and in the style of the surrounding code (tabs, typed GDScript, short comments \
that say why, no class_name: preload scripts by path). Walkable ground, stairs and ramps follow the layout below (a \
stair's collider a ramp no steeper than 37 degrees). The walk probe's legs are the user's to add, so name any new level \
in your summary. Baked \
scenes may not contain MultiMesh or scripts.
Budget: this task may spend up to ${budget.limit:.2f} of API credit. You'll be told when most of it is used; then stop \
delegating and finish. Prefer a few well-briefed helpers over many.
{"This run uses the offline test model: nothing here is a real model's work." if fake else ""}

<world_layout path="{LAYOUT}">
{layout}
</world_layout>"""
    return [{"type": "text", "text": text, "cache_control": {"type": "ephemeral"}}]


def helper_system(contractor: Contractor, ws: Workspace) -> list[dict]:
    layout = ws.base_text(LAYOUT)
    text = f"""You are a helper working for {contractor.name}, the {contractor.role} in Hyprtown, on a Godot 4.7 \
project written in GDScript. The first message is your brief from {contractor.name}. Do exactly that piece of work in \
the repository with your tools, then reply with a short report: what you changed (files and why), anything you could \
not do, and anything {contractor.name} should check.

Work efficiently: find the right place with search or list_files, read only what you need, prefer edit_file for \
changes to existing files and write_file for new ones. Match the surrounding style (tabs, typed GDScript, short \
comments that say why, no class_name: preload scripts by path). You cannot run Godot; {contractor.name} runs the checks.
Only .gd, .gdshader, .md and .txt files under {WRITABLE_TEXT} (except {GAME_OFF_LIMITS_TEXT}), and the world's Godot \
tests (tests/*.gd, except {OFF_LIMITS_TEXT}), and Blender scripts for new buildings as tools/blender/mason/<name>.py \
(tools/blender/mason/GUIDE.md: they import tools/blender/nordic_kit.py and mason_parts.py; you never write a .glb, the server \
builds it in the sandbox), can change; the tools refuse anything else. If your brief needs something outside that, say so in \
your report instead of working around it. Change what an existing test checks only when your brief says the requested \
behaviour changes it, and name the test in your report.

<world_layout path="{LAYOUT}">
{layout}
</world_layout>"""
    return [{"type": "text", "text": text, "cache_control": {"type": "ephemeral"}}]


def helper_name(value: object, index: int) -> str:
    text = " ".join(str(value or "").split())[:24]
    text = re.sub(r"[^A-Za-z' -]", "", text).strip()
    return text or f"Helper {index}"


def text_of(content: list[dict]) -> str:
    return "\n\n".join(b.get("text", "") for b in content if b.get("type") == "text").strip()


def shown_as(look: Look, index: int, spec: str) -> str:
    """A camera's picture in words: the place it found (else its view), and what it showed switched."""
    where = look.places.get(index) or spec.split("|")[0].removeprefix("view:").removeprefix("place:")
    return f"{where}, {look.states.get(index) or 'as the world starts'}"


def _result(tool_use_id: str, text: str, error: bool = False) -> dict:
    return {"type": "tool_result", "tool_use_id": tool_use_id, "content": text, "is_error": error}


def _without_pictures(value):
    """The pictures a lead saw are saved beside its log; the log keeps a note instead of the image data."""
    if isinstance(value, dict):
        if value.get("type") == "image":
            return {"type": "image", "source": "(picture saved in the run's looks folder)"}
        return {key: _without_pictures(item) for key, item in value.items()}
    if isinstance(value, list):
        return [_without_pictures(item) for item in value]
    return value


def plain_detail(detail: str) -> str:
    """Runs logged before API errors were put plainly still hold the SDK's raw text; say it plainly."""
    if "credit balance is too low" in detail:
        saved = detail[detail.find("What was done so far"):] if "What was done so far" in detail else ""
        return f"{NO_CREDIT} {saved}".strip()
    return detail


# How much of a run's finish summary Builder's context keeps per run (five runs, so at most about 12,000 characters).
SUMMARY_CHARS = 2400


def finish_summary(detail: str, limit: int = SUMMARY_CHARS) -> str:
    """A run's finish summary for Builder's context: whole, or cut at a sentence near `limit` with a note saying so."""
    text = " ".join(str(detail or "").split())
    if len(text) <= limit:
        return text
    cut = text[:limit]
    end = max(cut.rfind(". "), cut.rfind("! "), cut.rfind("? "))
    cut = cut[: end + 1] if end > limit // 2 else cut.rstrip()
    return f"{cut} […the rest ({len(text) - len(cut)} more characters) is in the run's log on its Work tab]"


# How much of the lead's own last words a failed run's detail keeps, after its reason.
LAST_WORDS_CHARS = 1500


def checks_failed(result: dict, attempts: int, words: str, who: str = "Mason") -> str:
    """The detail of a run whose final checks failed every attempt: the reason first (failure_reason), then what the
    lead said last, which is often the best explanation (it once was dropped whole). Checks that can't run on this
    computer say so first (CANT_CHECK, which ends the job: jobs.CANT_RUN)."""
    cant = cannot_run(result)
    text = (f"{CANT_CHECK}: {cant}." if cant else
            f"The checks still failed after {attempts} attempts: {failure_reason(result)}.")
    words = " ".join(str(words or "").split())
    if words:
        more = "…" if len(words) > LAST_WORDS_CHARS else ""
        text += f" {who}'s last words: “{words[:LAST_WORDS_CHARS]}{more}”"
    return text


# Sentences a run's summary may hold about the server's own steps, which aren't the change and were once wrong in a
# commit ("the change hasn't been applied yet" in a commit that was applied): left out of the commit message.
NARRATION = re.compile(r"(?i)\b(?:(?:has|have)n[’']?t been (?:applied|merged)|"
                       r"not (?:yet )?(?:been )?(?:applied|merged)|"
                       r"(?:will|would|is going to) be (?:applied|merged|committed|reviewed)|"
                       r"(?:once|after|when|until) (?:you|the owner) (?:approve|review|merge|apply)|"
                       r"awaiting (?:your |the owner's )?(?:review|approval)|"
                       r"(?:the )?(?:server|agora|hyprtown)(?:'s)? (?:will )?(?:run|runs|check|checks|commit|commits)|"
                       r"(?:all |the )?checks? (?:passed|pass|will|should|are running|ran)\b)")


def without_narration(summary: str) -> str:
    """The summary without the sentences that narrate the checks, the commit, the review or the merge."""
    kept = []
    for line in summary.splitlines():
        if line.startswith("(") and NARRATION.search(line):
            continue
        parts = re.split(r"(?<=[.!?])\s+", line)
        kept.append(" ".join(part for part in parts if not NARRATION.search(part)))
    return re.sub(r"\n{3,}", "\n\n", "\n".join(kept)).strip()


def commit_message(title: str, summary: str, files: list[str], result: dict, run_id: str, job: str = "",
                   found: str = "") -> str:
    """A real commit message: the title (a job's own, with "run n" only after the first), what was done (the run's
    summary, without narration of the checks or the merge), what it found (the Lab's results), the files, the checks
    that passed, and trailers naming the run and the job."""
    body = [f"What I did: {without_narration(summary) or 'see the files below.'}"]
    if found.strip():
        body.append(f"What I found: {found.strip()}")
    shown = sorted(files)
    body.append("Files: " + ", ".join(shown[:20]) + (f" and {len(shown) - 20} more" if len(shown) > 20 else ""))
    passed = [str(step.get("name")) for step in result.get("steps") or []
              if isinstance(step, dict) and step.get("passed")]
    if passed:
        body.append("Checks passed: " + ", ".join(passed) + (" (offline stand-ins)" if result.get("fake") else ""))
    trailers = [f"Agora-Run: {run_id}"] + ([f"Agora-Job: {job}"] if job else [])
    return f"{one_line(title, 72)}\n\n" + "\n\n".join(body) + "\n\n" + "\n".join(trailers)


def one_line(text: str, limit: int) -> str:
    text = " ".join(str(text or "").split())
    return text if len(text) <= limit else text[: limit - 1] + "…"


def checks_record(result: dict, final: bool) -> dict:
    """A run of the sandboxed checks as the run.checks event records it: verdicts, times and short summaries."""
    steps = [step for step in result.get("steps", []) if isinstance(step, dict)]
    return {"passed": bool(result.get("passed")), "fake": bool(result.get("fake")), "final": final,
            "steps": [{"name": str(step.get("name", "")), "passed": bool(step.get("passed")),
                       "seconds": step.get("seconds", 0), "summary": str(step.get("summary", ""))[:200],
                       **({"on_main": True} if step.get("on_main") else {})}
                      for step in steps]}


class TaskRun:
    """One approved task, from worktree to review. Emits every state change as a run event."""

    job: str = ""  # the Job this run belongs to (jobs.py): named in its commit's trailer
    cc_model = ""  # the Claude Code model it runs on (models.claude_code_model; claude_code.model_args)

    def __init__(self, runner: "TaskRunner", run: dict, contractor: Contractor, title: str, brief: str,
                 budget_usd: float, benches: int, continues: dict | None = None, engine: str = "api"):
        self.runner = runner
        self.engine = engine  # "api": the lead/helper loop below; "claude_code": the owner's Claude Code (claude_code.py)
        self.run = run
        self.contractor = contractor
        self.title = title
        self.brief = brief
        self.continues = continues  # a failed task's saved work, as described by TaskRunner.saved_work
        self.carried: list[str] = []
        self.looks = 0
        self.last_views: list[str] = []
        # Each look's record, for whether the run saw its change as it ended (eyes.seen_verdict, DECISIONS 260).
        self.seen_looks: list[dict] = []
        self.budget = Budget(budget_usd)
        self.benches = max(1, min(benches, 3))
        self.free_benches = list(range(self.benches))
        self.slots = asyncio.Semaphore(self.benches)
        self.helper_count = 0
        self.active_helpers = 0
        self.helpers_done = asyncio.Event()
        self.helpers_done.set()
        self.finished = False
        self.outcome: tuple[str, str] = ("failed", "")
        self.finish_attempts = 0
        self.last_state = ""  # the lead's latest state words, so a cap that stops it can say what it was doing
        self.warned: set[str] = set()
        self.ws: Workspace | None = None
        self.asking = False  # a question to Genesis waits for its answer (ask_genesis)
        self.auto_merging = False  # its change merges on its own once the run has ended (automerge.py)
        self.tools = lead_tools_for(contractor, runner.charter)
        self.folder = agora_home() / "runs" / run["id"]
        self.folder.mkdir(parents=True, exist_ok=True)

    @property
    def model(self):
        return self.runner.model

    async def emit(self, event: dict) -> None:
        if self.run.get("status") == "running" or event["type"] in ("run.finished", "run.merge"):
            await self.runner.runs.emit(self.run, event)

    async def lead_state(self, state: str, detail: str) -> None:
        if self.asking and state not in ("waiting", "needs_you"):
            return  # while a question waits, a helper finishing doesn't make the lead look busy
        self.last_state = detail
        await self.emit({"type": "lead.state", "state": state, "detail": detail})

    async def pace(self, seconds: float) -> None:
        """Offline runs pause so the world can walk helpers about; real model calls take their own time."""
        if self.runner.fake:
            await asyncio.sleep(seconds / speed())

    def log(self, agent_id: str, message: dict) -> None:
        with (self.folder / f"{agent_id}.jsonl").open("a", encoding="utf-8") as handle:
            handle.write(json.dumps(_without_pictures(message), ensure_ascii=False) + "\n")

    async def respond(self, agent_id: str, system, tools, messages) -> tuple[Reply, str]:
        """One model step, paid for from the budget. Returns the reply and, the first time the budget
        is nearly used, a note for the agent to wrap up."""
        self.budget.check()
        reached = self.runner.charter.budget_check(self.contractor.id)
        if reached:  # the contractor's daily budget (DECISIONS 140), across all it did today
            raise BudgetExceeded(reached)
        reply = await self.model.respond(agent_id, system, tools, messages)
        before = self.budget.spent
        self.budget.add(reply.model, reply.usage)
        budgets.record(self.contractor.id, self.budget.spent - before)
        await self.emit({"type": "run.usage", "usage": self.budget.snapshot()})
        note = ""
        if self.budget.nearly and agent_id not in self.warned:
            self.warned.add(agent_id)
            note = (f"[Hyprtown] About ${self.budget.spent:.2f} of this task's ${self.budget.limit:.2f} budget is used. "
                    + ("Start no new work: make sure the checks pass and call finish now."
                       if agent_id == "lead" else "Finish the edit you are on and report now."))
        return reply, note

    # ---- the whole run -----------------------------------------------------------------

    async def execute(self) -> None:
        try:
            await self._execute()
        finally:
            self.runner.tasks.pop(self.run["id"], None)
            self.runner.runs.tasks.pop(self.run["id"], None)

    async def _execute(self) -> None:
        outcome, detail, kept = "failed", "", False
        try:
            self.ws = await asyncio.to_thread(Workspace.create, self.run["id"], self.runner.repo)
            await self.emit({"type": "run.workspace", "branch": self.ws.branch, "base": self.ws.base,
                             "started_on": self.ws.started_on})
            if self.continues:
                await self.lead_state("reviewing", f"Picking up the saved work of {self.continues['title']}")
                self.carried = await asyncio.to_thread(self.ws.carry, self.continues["base"], self.continues["sha"])
            if self.engine == "claude_code":
                outcome, detail = await claude_code.ClaudeCodeLead(self, self.runner.engine).run()
            else:
                outcome, detail = await self.lead()
        except asyncio.CancelledError:
            # Cancelled by the user: nothing is kept. Cancelled because the Agora server is stopping (Ctrl+C):
            # the private copy is left as it is, and the next start keeps its work on the branch (recover()),
            # as for a server that was killed outright.
            if self.run["id"] in self.runner.runs.cancelling:
                self.runner.runs.cancelling.discard(self.run["id"])
                await asyncio.to_thread(self._cleanup, False)
            raise
        except ws_module.CarryFailed as error:
            detail = str(error)
            await asyncio.to_thread(self._cleanup, False)
            self.ws = None  # nothing of this run's own to keep; the saved work stays on its old branch
        except ws_module.LinkMade as error:
            detail = str(error)
            # Not kept: the code that made the link is part of the work, and continuing it would run it again.
            await asyncio.to_thread(self._cleanup, False)
            self.ws = None
        except (BudgetExceeded, claude_code.EngineFailed) as error:
            detail = str(error)
        except (PolicyError, ProposalError) as error:
            detail = str(error)
        except ws_module.subprocess.CalledProcessError as error:
            detail = f"git could not prepare the private copy: {(error.stderr or error.stdout or '').strip()[:300]}"
        except anthropic.AuthenticationError:
            detail = "No valid Anthropic API key. Set ANTHROPIC_API_KEY and restart the Hyprtown server."
        except anthropic.APIStatusError as error:
            detail = api_error_text(error)
        except anthropic.APIConnectionError:
            detail = "Could not reach the Anthropic API."
        except Exception as error:  # A silent failure would look like helpers stuck at their benches.
            self.runner.log.exception("task run failed")
            detail = f"Hyprtown server error: {error}"
        if outcome == "failed":
            detail, kept = await asyncio.to_thread(self._keep_work_in_progress, detail)
            detail = await self.ended_badly(detail, kept)
        elif outcome == "no_changes":
            await asyncio.to_thread(self._cleanup, False)
        else:
            await asyncio.to_thread(self._cleanup, True)
            kept = True
        if self.continues and kept:
            # The saved work now lives on this run's branch, so the old branch has nothing left to offer.
            await asyncio.to_thread(ws_module.discard_branch, self.runner.repo, self.continues["branch"])
        await self.emit({"type": "run.finished", "status": "failed" if outcome == "failed" else "completed",
                         "detail": detail})
        if outcome == "review" and self.auto_merging:
            asyncio.get_running_loop().create_task(self.runner.automerge.run(self.run["id"]))

    # Whether a failure is posted to the owner's inbox (reports.py), linked to the task's approval.
    reports_failures = True

    async def ended_badly(self, detail: str, kept: bool) -> str:
        """A run that failed: its words get where the full log is and the next step, and the same words go to the
        server log and (reports_failures) the owner's inbox beside the task's approval. The run record and the
        contractor's next reply (recent_work) read the run.finished detail this returns."""
        name = self.contractor.name
        detail = str(detail or "").strip() or f"{name} stopped without saying why."
        folder = shown_path(self.folder)
        if folder not in detail:
            detail += f" The full log is in {folder}/."
        saved = "its work so far is saved" if kept else "nothing was kept"
        detail += f" Next step: once the cause is fixed, ask {name} to try again ({saved}), or ask {name} what it needs."
        self.runner.log.warning("task %s (%s) failed: %s", self.run["id"], one_line(self.title, 80),
                                one_line(detail, 700))
        if self.reports_failures:
            try:
                reports.post(self.contractor.id, CHANGE, f"“{one_line(self.title, 80)}” failed: {one_line(detail, 500)}",
                             approval_id=str(self.run.get("approval_id") or ""))
            except OSError:  # the run record still says why
                self.runner.log.exception("posting a failed task's report failed")
            try:
                await self.runner.on_approvals()
            except Exception:  # a world that can't be told now hears on its next connect
                self.runner.log.exception("telling the worlds about a failed task failed")
        return detail

    def _cleanup(self, keep_branch: bool) -> None:
        if self.ws:
            self.ws.remove(delete_branch=not keep_branch)

    def _keep_work_in_progress(self, detail: str) -> tuple[str, bool]:
        """A failed run keeps what its helpers wrote on its branch, if every file is one tasks may change."""
        if not self.ws:
            return detail, False
        try:
            if self.ws.changes() and not self.ws.violations():
                self.ws.commit(f"Work in progress: {self.title}\n\nBuilder task {self.run['id']} did not finish: {detail}")
                self.ws.remove(delete_branch=False)
                return f"{detail} What was done so far is on branch {self.ws.branch}; nothing was merged.", True
        except (PolicyError, OSError, ws_module.subprocess.CalledProcessError):
            pass
        self.ws.remove(delete_branch=True)
        return detail, False

    # ---- the lead ----------------------------------------------------------------------

    def kickoff(self, ending: str = "Read what you need, share your plan, then delegate. Finish by calling "
                                     "finish(summary).") -> str:
        text = f"Task approved by the user: {self.title}\n\n{self.brief}\n\n"
        if self.run.get("asked_by"):
            asker = self.runner.charter.get(str(self.run["asked_by"]))
            text += f"{asker.name if asker else 'Genesis'} asked for this on the user's behalf; the user approved it.\n\n"
        if self.continues:
            previous = self.runner.runs.snapshots.get(self.continues["run_id"], {})
            parts = [f"This continues your earlier task \"{self.continues['title']}\" ({self.continues['run_id']}), "
                     f"which stopped before finishing: {plain_detail(previous.get('detail', ''))[:500]}",
                     "Its saved work is already in your private copy as uncommitted changes: "
                     + (", ".join(self.carried) or "(nothing)")
                     + ". Read those files first to see what is done and what is left, then share a plan for the rest."]
            for item in previous.get("artifacts", []):
                if item.get("kind") in ("plan", "report"):
                    parts.append(f"<{item['kind']} title=\"{item.get('title', '')}\">\n{str(item.get('body', ''))[:1500]}"
                                 f"\n</{item['kind']}>")
            text += "\n\n".join(parts) + "\n\n"
        return text + ending

    async def lead(self) -> tuple[str, str]:
        self.tools = lead_tools_for(self.contractor, self.runner.charter)
        system = lead_system(self.contractor, self.ws, self.budget, self.benches, self.runner.fake,
                             can_ask=ASK_TOOL in self.tools)
        messages: list[dict] = [{"role": "user", "content": self.kickoff()}]
        self.log("lead", messages[0])
        await self.lead_state("reviewing", "Reading the brief")
        nudged = False
        for _ in range(LEAD_ROUNDS):
            reply, note = await self.respond("lead", system, self.tools, messages)
            messages.append({"role": "assistant", "content": reply.content})
            self.log("lead", messages[-1])
            if reply.stop_reason == "refusal":
                return "failed", f"{self.contractor.name} declined this task."
            uses = [b for b in reply.content if b.get("type") == "tool_use"]
            if not uses:
                if self.finished:
                    break
                if nudged:
                    return "failed", f"{self.contractor.name} stopped without finishing: {text_of(reply.content)[:300]}"
                nudged = True
                messages.append({"role": "user", "content": "You haven't called finish. If the work is done, call "
                                 "run_checks and then finish(summary). If it can't be done, call finish with a "
                                 "summary of what is missing and why."})
                self.log("lead", messages[-1])
                continue
            if reply.stop_reason == "max_tokens":
                results = [_result(b["id"], "Your reply was cut off at the output limit before this call was "
                                   "complete, so it was not run. Try again with less in one step.", True) for b in uses]
            else:
                results = await self.lead_tools(uses)
            content: list[dict] = results + ([{"type": "text", "text": note}] if note else [])
            messages.append({"role": "user", "content": content})
            self.log("lead", messages[-1])
            if self.finished:
                return self.outcome
        return "failed", f"{self.contractor.name} ran out of steps before finishing."

    async def lead_tools(self, uses: list[dict]) -> list[dict]:
        """The lead's calls from one reply, together. If one ends the run, the others (a helper at its bench)
        stop too, rather than go on working in a copy that is about to be removed. A reply that asks Genesis asks
        once, and its run_checks or finish wait for the next step: nothing is handed over while a question waits."""
        refused: dict[str, dict] = {}
        asked = False
        for block in uses:
            if block.get("name") == "ask_genesis":
                if asked:
                    refused[block["id"]] = _result(block["id"], "One question at a time: wait for Genesis' answer to "
                                                   "the first, then ask again if you still need to.", True)
                asked = True
        if asked:
            for block in uses:
                if block.get("name") in WAIT_FOR_ANSWER:
                    refused[block["id"]] = _result(block["id"], "Wait for Genesis' answer before calling this; call "
                                                   "it again in your next step.", True)

        async def done(result: dict) -> dict:
            return result

        calls = [asyncio.ensure_future(done(refused[block["id"]]) if block["id"] in refused else self.lead_tool(block))
                 for block in uses]
        try:
            return list(await asyncio.gather(*calls))
        except BaseException:
            for call in calls:
                call.cancel()
            await asyncio.gather(*calls, return_exceptions=True)
            raise

    async def after_sandbox(self) -> None:
        """The task's own code just ran in the sandbox, in the private copy. The server's tools refuse links,
        and nothing a task makes needs one, so a link it left behind ends the run."""
        made = await asyncio.to_thread(self.ws.new_links)
        if made:
            shown = "; ".join(made[:3]) + (f" and {len(made) - 3} more" if len(made) > 3 else "")
            raise ws_module.LinkMade(f"The code in this change made a link in the private copy while it ran in the "
                                     f"sandbox ({shown}). Tasks may not make links, so the run was stopped and its "
                                     "work was not kept; nothing was merged.")

    async def lead_tool(self, block: dict) -> dict:
        name, args, use_id = block.get("name"), block.get("input"), block["id"]
        if not isinstance(args, dict):
            return _result(use_id, json.dumps({"INVALID_INPUT": json.dumps(args)}), True)
        if self.asking and (name == "ask_genesis" or name in WAIT_FOR_ANSWER):
            return _result(use_id, "A question to Genesis is waiting for its answer; call this again after it comes.",
                           True)
        try:
            if name in ("list_files", "read_file", "search"):
                await self.lead_state("reviewing", self.describe(name, args))
                return _result(use_id, await asyncio.to_thread(self.read_tool, name, args))
            if name == "share_plan":
                plan = str(args.get("plan", "")).strip()[:3000]
                if not plan:
                    return _result(use_id, "plan is empty", True)
                await self.artifact("", "plan", "Plan", plan)
                return _result(use_id, "Shared. The user can read it on the results table.")
            if name == "delegate":
                return await self.delegate(use_id, args)
            if name == "run_checks":
                await self.helpers_done.wait()
                await self.lead_state("overseeing", "Running the checks")
                result = await self.runner.checks.run(self.ws, self.folder / "checks")
                await self.after_sandbox()
                await self.emit({"type": "run.checks", "checks": checks_record(result, False)})
                await self.lead_state("reviewing", "Reading the check results")
                return _result(use_id, summary_text(result), not result["passed"])
            if name == "look":
                return await self.look(use_id, args)
            if name == "ask_genesis":
                return await self.ask_genesis(use_id, args)
            if name == "finish":
                return await self.finish(use_id, args)
            return _result(use_id, f"Unknown tool {name!r}.", True)
        except PolicyError as error:
            return _result(use_id, str(error), True)

    def read_tool(self, name: str, args: dict) -> str:
        if name == "list_files":
            return self.ws.list_files(args.get("path", "."), args.get("pattern", ""))
        if name == "read_file":
            return self.ws.read(args.get("path"), args.get("offset", 1), args.get("limit", ws_module.READ_LINES))
        return self.ws.search(args.get("pattern"), args.get("path", "."))

    @staticmethod
    def describe(name: str, args: dict) -> str:
        path = str(args.get("path") or "the repository")
        return {
            "list_files": f"Looking through {path}",
            "read_file": f"Reading {path}",
            "search": f"Searching for '{str(args.get('pattern', ''))[:40]}'",
            "edit_file": f"Editing {path}",
            "write_file": f"Writing {path}",
        }.get(name, name)

    async def look(self, use_id: str, args: dict) -> dict:
        specs = cameras(args.get("views"))  # a PolicyError explains the format to the lead
        await self.helpers_done.wait()  # a picture of half-edited files helps nobody
        self.looks += 1
        await self.lead_state("reviewing", f"Looking at the world ({len(specs)} view{'s' if len(specs) != 1 else ''})")
        lines = []
        # The Mason's buildings (DECISIONS 187): its changed Blender scripts built first, in the sandbox, so the look
        # shows what they make now.
        scripts = blender.script_names(await asyncio.to_thread(self.ws.changes), self.ws.root)
        previews: list[Path] = []
        if scripts and not self.runner.eyes.fake:
            async with godot_turn():
                built = await blender.build(self.ws.root, self.runner.repo, self.folder / "looks",
                                            scripts, preview=bool(args.get("blender_preview")))
            await self.after_sandbox()
            lines.append(f"Blender: {built['summary']}" + (f"\n{built['excerpt']}" if built["excerpt"] else ""))
            previews = built["previews"]
        work = await asyncio.to_thread(self.work_print)
        look = await self.runner.eyes.look(self.ws.root, self.runner.repo, self.folder / "looks", f"look{self.looks}",
                                           specs)
        await self.after_sandbox()
        if look.images:
            self.last_views = look.labels
        shown = [shown_as(look, specs.index(spec), spec) for spec in look.labels]
        # A look counts as seeing the change only if nothing edited it while the picture was taken (a helper the API
        # engine started in the same reply could).
        if await asyncio.to_thread(self.work_print) != work:
            work = ""
        self.seen_looks.append({"n": self.looks, "work": work, "shown": shown,
                                "switched": any(look.switched(specs.index(spec)) for spec in look.labels)})
        await self.lead_state("reviewing", "Studying the pictures")
        if look.images:
            lines.append(f"{len(look.images)} picture{'s' if len(look.images) != 1 else ''} of your private copy, "
                         "as the world would load it:")
            lines += [f"{number}. {label} ({words})" for number, (label, words) in enumerate(zip(look.labels, shown), 1)]
        if look.missing:
            lines.append("No such viewpoint: " + ", ".join(look.missing) + ".")
        if look.states_missing:
            lines.append("Nothing switches that way, so those pictures show it as it starts: "
                         + ", ".join(look.states_missing) + ". What switches: "
                         + (", ".join(entry.split("=")[0] for entry in look.switches) or "nothing in the world as built")
                         + "; times of day: day, dusk.")
        if look.available:
            lines.append("Named viewpoints: " + ", ".join(f"view:{view}" for view in look.available) + ".")
        if look.error:
            lines.append(look.error)
        if previews:
            lines.append(f"Then {len(previews)} Blender preview{'s' if len(previews) != 1 else ''} (Cycles, the model "
                         "alone on stand-in rock, not how the world lights it): " + ", ".join(p.stem for p in previews))
        content: list[dict] = [{"type": "text", "text": "\n".join(lines)}]
        for path in [*look.images, *previews]:
            content.append({"type": "image", "source": {"type": "base64", "media_type": "image/jpeg",
                                                         "data": base64.b64encode(path.read_bytes()).decode("ascii")}})
        return {"type": "tool_result", "tool_use_id": use_id, "content": content, "is_error": not look.images}

    def work_print(self) -> str:
        """What the change is now, as one fingerprint of the files it changed (the bake's own outputs aside), so a look
        can be told from one taken before the change's last edit."""
        digest = hashlib.sha1()
        for relative in self.ws.changes():
            if relative in ws_module.BAKED or relative.endswith(".scn") or ws_module.mason_art(relative):
                continue  # what the bake and the Blender builds make again from the change, not the change
            digest.update(relative.encode("utf-8") + b"\0")
            path = Path(self.ws.root) / relative
            if path.is_file() and not path.is_symlink():
                digest.update(hashlib.sha1(path.read_bytes()).digest())
        return digest.hexdigest()

    async def ask_genesis(self, use_id: str, args: dict) -> dict:
        """The lead asks Genesis (questions.py) and waits, spending nothing, for the answer or the timeout."""
        questions = self.runner.questions
        if self.charter_refuses_asking() or questions is None:
            return _result(use_id, "Asking Genesis isn't available in this Hyprtown server.", True)
        if self.asking:
            return _result(use_id, "A question to Genesis is already waiting for its answer.", True)
        self.asking = True
        try:
            question = args.get("question")
            await self.lead_state("waiting", f"Asking Genesis: {' '.join(str(question or '').split())[:80]}")

            async def on_status(status: str, q: dict) -> None:
                if status == "with_you":
                    await self.lead_state("needs_you", "Waiting for your answer: "
                                          + " ".join(str(q.get("text", "")).split())[:80])

            text, error = await questions.ask(self.contractor, self.run, question, args.get("options"), on_status)
        finally:
            self.asking = False
        await self.lead_state("reviewing", "Reading the answer")
        return _result(use_id, text, error)

    def charter_refuses_asking(self) -> bool:
        contractor = self.runner.charter.get(self.contractor.id) or self.contractor
        return self.runner.charter.active(contractor, ASK) != "allow"

    async def review_pictures(self, views: object) -> str:
        """Each view before and after the change, for the review. Returns a note for the summary if none."""
        try:
            specs = cameras(views)
        except PolicyError as error:
            return f"No before-and-after pictures: {error}"
        await self.lead_state("reviewing", "Taking before-and-after pictures")
        folder = self.folder / "review"
        after = await self.runner.eyes.look(self.ws.root, self.runner.repo, folder, "after", specs, bake_first=False)
        before = await self.runner.eyes.look_at_commit(self.runner.repo, self.ws.base, folder, "before", specs)
        if not after.images:
            return f"No before-and-after pictures: {after.error or 'nothing rendered'}"

        def picture(look: Look, spec: str) -> str:
            return str(look.images[look.labels.index(spec)].relative_to(self.folder)) if spec in look.labels else ""

        pairs = [{"view": spec, "before": picture(before, spec), "after": picture(after, spec),
                  **switched_pair(before, after, index)} for index, spec in enumerate(specs)]
        await self.artifact("", "pictures", "Before and after", json.dumps({"pairs": pairs}))
        return ""

    async def artifact(self, helper_id: str, kind: str, title: str, body: str) -> None:
        count = len(self.run.get("artifacts", []))
        await self.emit({"type": "artifact.created", "id": f"{self.run['id']}-a{count + 1}", "helper_id": helper_id,
                         "kind": kind, "title": title, "body": body})

    # ---- helpers -----------------------------------------------------------------------

    async def delegate(self, use_id: str, args: dict) -> dict:
        brief = args.get("brief")
        if not isinstance(brief, str) or len(brief.strip()) < 10:
            return _result(use_id, "brief must describe the job (at least a sentence).", True)
        if self.helper_count >= MAX_HELPERS:
            return _result(use_id, f"This task may use at most {MAX_HELPERS} helpers; do the rest with the ones "
                           "you have or finish.", True)
        self.helper_count += 1
        index = self.helper_count
        label = helper_name(args.get("name"), index)
        # Counted as busy before anything awaits, so checks or finish called in the same reply wait for it.
        self.active_helpers += 1
        self.helpers_done.clear()
        await self.lead_state("delegating", f"Briefing {label}")
        try:
            async with self.slots:
                bench = self.free_benches.pop(0)
                try:
                    report, failed = await self.helper(f"h{index}", label, bench, brief.strip())
                finally:
                    self.free_benches.append(bench)
                    self.free_benches.sort()
        finally:
            self.active_helpers -= 1
            if self.active_helpers == 0:
                self.helpers_done.set()
                await self.lead_state("reviewing", "Reviewing the helpers' work")
            else:
                await self.lead_state("overseeing", "Waiting for helpers")
        return _result(use_id, f"{label} reports:\n{report}", failed)

    async def helper(self, helper_id: str, label: str, bench: int, brief: str) -> tuple[str, bool]:
        await self.emit({"type": "helper.spawned", "helper_id": helper_id, "role": re.sub(r"[^a-z]+", "-", label.lower()),
                         "label": label, "bench": bench, "detail": f"Walking to bench {bench + 1}"})
        await self.lead_state("overseeing", "Waiting for helpers")
        await self.pace(6.0)
        system = helper_system(self.contractor, self.ws)
        messages: list[dict] = [{"role": "user", "content": brief}]
        self.log(helper_id, messages[0])
        report, failed = "", False
        try:
            for _ in range(HELPER_ROUNDS):
                await self.helper_state(helper_id, "thinking", "Thinking")
                reply, note = await self.respond(helper_id, system, HELPER_TOOLS, messages)
                messages.append({"role": "assistant", "content": reply.content})
                self.log(helper_id, messages[-1])
                if reply.stop_reason == "refusal":
                    report, failed = "Declined this job.", True
                    break
                uses = [b for b in reply.content if b.get("type") == "tool_use"]
                if not uses:
                    report = text_of(reply.content) or "Done (no report)."
                    break
                results = []
                for block in uses:
                    if reply.stop_reason == "max_tokens":
                        results.append(_result(block["id"], "Cut off at the output limit before this call was "
                                               "complete; not run. Write smaller pieces.", True))
                        continue
                    results.append(await self.helper_tool(helper_id, block))
                    await self.pace(1.5)
                content: list[dict] = results + ([{"type": "text", "text": note}] if note else [])
                messages.append({"role": "user", "content": content})
                self.log(helper_id, messages[-1])
            else:
                report, failed = "Ran out of steps before finishing.", True
        except BudgetExceeded:
            report, failed = "Stopped: the task's budget is used up.", True
        except asyncio.CancelledError:
            raise
        except anthropic.APIStatusError as error:
            report, failed = f"Stopped: {api_error_text(error)}", True
        except Exception as error:
            self.runner.log.exception("helper failed")
            report, failed = f"Stopped by an error: {error}", True
        await self.helper_state(helper_id, "failed" if failed else "done", "Stopped" if failed else "Report ready")
        await self.artifact(helper_id, "report", f"{label}'s report", report)
        await self.pace(1.5)
        await self.helper_state(helper_id, "returning", f"Bringing the report to {self.contractor.name}")
        # The world walks the helper back; it leaves the yard a little later.
        asyncio.get_running_loop().call_later(16.0 / (speed() if self.runner.fake else 1.0), lambda: asyncio.ensure_future(
            self.runner.runs._leave(self.run, helper_id)))
        return report, failed

    async def helper_state(self, helper_id: str, state: str, detail: str) -> None:
        await self.emit({"type": "helper.state", "helper_id": helper_id, "state": state, "detail": detail})

    async def helper_tool(self, helper_id: str, block: dict) -> dict:
        name, args, use_id = block.get("name"), block.get("input"), block["id"]
        if not isinstance(args, dict):
            return _result(use_id, json.dumps({"INVALID_INPUT": json.dumps(args)}), True)
        if name not in ("list_files", "read_file", "search", "edit_file", "write_file"):
            return _result(use_id, f"Unknown tool {name!r}.", True)
        await self.helper_state(helper_id, "working", self.describe(name, args))
        try:
            if name == "edit_file":
                text = await asyncio.to_thread(self.ws.edit, args.get("path"), args.get("old_text"),
                                               args.get("new_text"), args.get("replace_all", False))
            elif name == "write_file":
                text = await asyncio.to_thread(self.ws.write, args.get("path"), args.get("content"))
            else:
                text = await asyncio.to_thread(self.read_tool, name, args)
            return _result(use_id, text)
        except PolicyError as error:
            return _result(use_id, str(error), True)

    # ---- finishing ---------------------------------------------------------------------

    async def finish(self, use_id: str, args: dict) -> dict:
        summary = str(args.get("summary") or "").strip()[:3000]
        if not summary:
            return _result(use_id, "summary is required: tell the user what changed and why.", True)
        await self.helpers_done.wait()
        changes = await asyncio.to_thread(self.ws.changes)
        work_now = await asyncio.to_thread(self.work_print)
        if not changes:
            self.finished = True
            self.outcome = ("no_changes", f"Finished without changing anything. {summary}")
            return _result(use_id, "No files changed, so there is nothing to review. The task ends here.")
        await self.lead_state("overseeing", "Running the final checks")
        result = await self.runner.checks.run(self.ws, self.folder / "checks")
        await self.after_sandbox()
        await self.emit({"type": "run.checks", "checks": checks_record(result, True)})
        if not result["passed"]:
            cant = cannot_run(result)  # no edit makes them start: the run ends now, not after three tries
            self.finish_attempts += 1
            if cant or self.finish_attempts >= MAX_FINISH_ATTEMPTS:
                self.finished = True
                self.outcome = ("failed", checks_failed(result, self.finish_attempts, summary, self.contractor.name))
            await self.lead_state("reviewing", "Reading the check results")
            if cant:
                return _result(use_id, f"{CANT_CHECK} ({cant}). No change can fix that, so the run ends here and the "
                                       "owner hears why.", True)
            return _result(use_id, "Not finished: the checks failed. Fix the problem, then call finish again.\n"
                           + summary_text(result), True)
        await self.lead_state("reviewing", "Committing the change")
        message = commit_message(self.title, summary, changes, result, self.run["id"], self.job)
        sha = await asyncio.to_thread(self.ws.commit, message)
        stat = await asyncio.to_thread(self.ws.stat, sha)
        diff = await asyncio.to_thread(self.ws.diff, sha)
        await self.artifact("", "diff", "Change", diff)
        await self.artifact("", "checks", "Checks", summary_text(result))
        if on_main_text(result):  # said on the card and in the outcome: these failures aren't this change's
            summary += f"\n\n[Hyprtown] {on_main_text(result)}"
        views = args.get("views") or self.last_views
        if views and not self.runner.eyes.fake:
            note = await self.review_pictures(views)
            await self.after_sandbox()
            if note:
                summary = f"{summary}\n\n({note})"
        review = {"branch": self.ws.branch, "base": self.ws.base, "started_on": self.ws.started_on, "sha": sha,
                  "summary": summary, "stat": stat,
                  "checks": {"passed": True, "fake": bool(result.get("fake")),
                             "steps": review_steps(result)}}
        try:
            review["views"] = cameras(views)  # where the contractor would picture it (automerge.py starts there)
        except PolicyError:
            pass
        # Done means seen (DECISIONS 260): for an ask about something visible, whether its own looks saw the change as
        # it ends, in the state asked about; the job's outcome carries it (jobs.py `seen`).
        if any(path.startswith(checks_module.GAME_CODE) or ws_module.mason_art(path) or ws_module.blender_script(path)
               for path in changes):
            seen = seen_verdict(f"{self.title}\n{self.brief}", self.seen_looks, work_now, summary, views or [])
            if seen:
                review["seen"] = seen
        # What it does to the tests already there, in plain words for the card: such a change always asks (DECISIONS 163).
        tests = test_change_words(await asyncio.to_thread(test_changes, self.ws.repo, self.ws.base, sha,
                                                          self.contractor.name))
        if tests:
            review["tests_changed"] = tests
        await self.emit({"type": "run.review", "review": review})
        on_its_own = await self.runner.request_review(self.run, self.contractor, review)
        self.finished = True
        self.auto_merging = bool(on_its_own)
        waiting = ("Waiting for your review in Work: it changes what an existing test checks, so it asks you "
                   "whatever its level." if tests else "Waiting for your review in Work.")
        self.outcome = ("review", on_its_own or waiting)
        return _result(use_id, "Handed to the user for review: they see your summary, the change and the checks.")


class TaskRunner:
    """Starts approved tasks, merges approved changes, and keeps the world told about both."""

    def __init__(self, runs: Runs, charter: Charter, fake: bool, on_approvals: Callable[[], Awaitable[None]],
                 model=None, checks=None, repo: Path | None = None, eyes=None, engine=None):
        import logging

        self.log = logging.getLogger("agora")
        self.runs = runs
        self.charter = charter
        self.fake = fake
        self.on_approvals = on_approvals
        self.model = model or (FakeTaskModel() if fake else ClaudeTaskModel())
        use_real_checks = os.environ.get("AGORA_CHECKS", "fake" if fake else "real") == "real"
        self.checks = checks or (Checks() if use_real_checks else FakeChecks())
        self.eyes = eyes or (Eyes() if use_real_checks else FakeEyes())
        self.previewing = ""  # the run whose change is open in a preview window
        self.publisher = None  # publish.Publisher, set by the server: a merge waits while GitHub's work merges in
        self.repo = repo or ws_module.repo_root()
        self.tasks: dict[str, asyncio.Task] = {}
        self.questions = None  # Questions (questions.py), set by the server: ask_genesis
        # Builder's engine (claude_code.py): the owner's Claude Code, or the API loop here. Tests pass their own.
        self.engine = engine or claude_code.Engine(fake)
        self.publisher = None  # Publisher (publish.py), set by the server: no merge while GitHub's is merging
        self.automerge = AutoMerger(self)  # small world changes merged on its own, and their Undo (automerge.py)
        charter.register("task.start", self.approve_start)
        charter.register("task.merge", self.approve_merge, self.reject_merge)
        charter.saved_work = self.saved_work
        self.recover()

    def recover(self) -> None:
        """At start. Runs the server was driving when it stopped are already marked interrupted: their work is
        kept on their branch, as a failed run's is, so Builder can continue it. A merge whose bake never
        finished stops saying the world is being built."""
        for run in list(self.runs.snapshots.values()):
            if run.get("source") != "task":
                continue
            if run.get("status") == "interrupted" and run.get("branch"):
                self._keep_interrupted_work(run)
            merge = run.get("merge") or {}
            if merge.get("status") == "merged" and merge.get("baking"):
                if merge.get("sha"):
                    ws_module.remove_detached(self.repo, agora_home() / "worktrees" / f"bake-{merge['sha'][:12]}")
                into = merge.get("into") or "your branch"
                self.runs.record(run, {"type": "run.merge", "merge": {
                    **merge, "baking": False, "baked": False,
                    "detail": f"Merged into {into}, but the Hyprtown server stopped while building the world; build it "
                              "again to see the change."}})

    def _keep_interrupted_work(self, run: dict) -> None:
        """Commit what an interrupted run's helpers wrote, if every file is one tasks may change, and remove its
        copy. The branch stays whenever it holds work: this, or a commit already under review."""
        folder = agora_home() / "worktrees" / run["id"]
        if not folder.exists():
            return  # dealt with at an earlier start, or it stopped before its copy was made; the branch is left be
        gitdir = ws_module.worktree_gitdir(self.repo, folder)
        ws = Workspace(self.repo, folder, gitdir or folder, run["branch"], run.get("base", ""))
        if gitdir and run.get("base"):
            try:
                (gitdir / "index.lock").unlink(missing_ok=True)  # left by a git command the stop cut short
                if ws.changes() and not ws.violations():
                    ws.commit(f"Work in progress: {run['title']}\n\nBuilder task {run['id']} was interrupted: "
                              "the Hyprtown server stopped while it was working.")
            except (PolicyError, OSError, ws_module.subprocess.CalledProcessError):
                self.log.exception("keeping the work of interrupted run %s failed", run["id"])
        kept = bool(self._saved_tip(run))
        ws.remove(delete_branch=not kept)
        if kept:
            self.runs.record(run, {"type": "run.detail", "detail": f"{run.get('detail', '')} What was done so far is "
                                   f"on branch {run['branch']}; nothing was merged.".strip()})

    def recent_work(self, contractor_id: str) -> list[str]:
        lines = []
        runs = [r for r in self.runs.snapshots.values() if r.get("contractor_id") == contractor_id and r.get("source") == "task"]
        for run in sorted(runs, key=lambda r: r.get("started_at", ""))[-5:]:
            merge = run.get("merge", {}).get("status")
            state = {"merged": "merged into the user's branch", "rejected": "rejected by the user",
                     "failed": "could not be merged", "undone": "merged on its own, then undone by the user"
                     }.get(merge, run["status"])
            if merge == "merged" and run["merge"].get("auto"):
                state = "merged on its own (every check passed; the user can say “undo that” to take it out)"
            if run["status"] in ("completed", "interrupted") and run.get("review") and not merge:
                state = "finished, waiting for the user's review"
            # The whole finish summary, so Builder can always say why a run stopped (it once cut off at 200
            # characters, right where the reason began); only a very long one is cut, and says so.
            detail = finish_summary(plain_detail(run.get("review", {}).get("summary") or run.get("detail", "")))
            line = f"- {run['title']} ({run['id']}): {state}. {detail}"
            if self._unfinished(run) and self._saved_tip(run):
                line += f" Its unfinished work is saved; to finish it, propose a task with continues=\"{run['id']}\"."
            if run["status"] == "failed":
                line += (" When this comes up, give the user its reason in plain words and offer the next step: try "
                         "again with the fix, or ask them how to go on.")
            lines.append(line)
        return lines

    @staticmethod
    def _unfinished(run: dict) -> bool:
        """A run that stopped before its change reached review: its saved work can be continued."""
        return run.get("status") in ("failed", "interrupted") and not run.get("review")

    def _saved_tip(self, run: dict) -> str:
        """The commit a failed run's saved work ends at, or "" if it saved nothing (or it has been taken over)."""
        if not run.get("branch", "").startswith("builder/") or not run.get("base"):
            return ""
        tip = ws_module.git(self.repo, "rev-parse", "--verify", "--quiet", f"refs/heads/{run['branch']}^{{commit}}",
                            check=False)
        return tip if re.fullmatch(r"[0-9a-f]{40,64}", tip) and tip != run["base"] else ""

    def saved_work(self, contractor: Contractor, run_id: str) -> dict:
        """What a failed or interrupted task of this contractor's left on its branch, for a new task to continue."""
        run = self.runs.snapshots.get(run_id)
        if not run or run.get("source") != "task" or run.get("contractor_id") != contractor.id:
            raise ProposalError(f"{run_id} is not one of your tasks. Your recent tasks list their ids.")
        tip = self._saved_tip(run) if self._unfinished(run) else ""
        if not tip:
            raise ProposalError(f"{run_id} has no saved work to continue.")
        problems = ws_module.check_range(self.repo, run["base"], tip)
        if problems:
            raise ProposalError(f"The saved work of {run_id} touches files tasks may not change: {', '.join(problems)}")
        return {"run_id": run_id, "title": run["title"], "branch": run["branch"], "base": run["base"], "sha": tip,
                **ws_module.range_stat(self.repo, run["base"], tip)}

    # ---- approvals ---------------------------------------------------------------------

    def approve_start(self, approval: dict) -> None:
        contractor = self.charter.get(approval["requested_by"])
        if contractor is None or not self.charter.active(contractor, CHANGE):
            raise ProposalError("The contractor no longer holds the capability to change the world.")
        asked_by = approval["payload"].get("asked_by")
        if asked_by:  # Genesis asked for it: the charter must still let it ask, and the line must still hold
            asker = self.charter.get(str(asked_by))
            if (asker is None or self.charter.active(asker, DELEGATE) != "allow"
                    or self.charter.reports_to(contractor.id) != asker.id):
                raise ProposalError(f"{asker.name if asker else 'Genesis'} may no longer ask {contractor.name} for work.")
        most = max_parallel(contractor.id)  # several runs at once, each in its own worktree (DECISIONS 169)
        if self.runs.active_count(contractor.id) >= most:
            raise RetryLater(f"{contractor.name} is still busy with {most} run{'s' if most != 1 else ''} at once. "
                             "Approve again when one finishes.")
        claude = self.engine.pick() == "claude_code"
        if claude and self.engine.may_start(contractor.id):
            raise RetryLater(self.engine.may_start(contractor.id))  # the day's runs are used, or the plan's limit
        reached = self.charter.budget_check(contractor.id, "task")
        if reached:
            raise RetryLater(reached)  # the contractor's daily budget (DECISIONS 140): the approval waits
        if claude:  # counted as it's decided, under the caps every engine shares (claude_code.claim, DECISIONS 168)
            refused = self.engine.claim(contractor.id)
            if refused:
                raise RetryLater(refused)
        payload = approval["payload"]
        asyncio.get_running_loop().create_task(self.start(contractor, payload, approval["id"],
                                                          **({"claimed": True} if claude else {})))

    async def start(self, contractor: Contractor, payload: dict, approval_id: str, claimed: bool = False) -> None:
        continues = payload.get("continues")
        engine = self.engine.pick()
        cc_model = ""
        if engine == "claude_code":
            if not claimed:
                await asyncio.to_thread(self.engine.count_run, contractor.id)
            from . import models
            cc_model = str(payload.get("model") or models.claude_code_model(contractor.id))
        budgets.record(contractor.id, tasks=1)
        run = await self.runs.begin(contractor.id, "task", payload["title"], note="",
                                    brief=payload["brief"], budget_usd=payload["budget_usd"], approval_id=approval_id,
                                    model="claude-code" if engine == "claude_code" else getattr(self.model, "model",
                                                                                                "offline-test"),
                                    engine=engine, **({"cc_model": cc_model} if cc_model else {}),
                                    **({"job": payload["job"]} if payload.get("job") else {}),
                                    **({"continues": continues["run_id"]} if continues else {}),
                                    **({"asked_by": payload["asked_by"]} if payload.get("asked_by") else {}))
        task_run = TaskRun(self, run, contractor, payload["title"], payload["brief"], payload["budget_usd"],
                           self.charter.benches(contractor), continues, engine=engine)
        task_run.job = str(payload.get("job") or "")
        task_run.cc_model = cc_model
        task = asyncio.create_task(task_run.execute())
        self.tasks[run["id"]] = task
        self.runs.tasks[run["id"]] = task
        asyncio.create_task(self._warm_eyes())

    async def _warm_eyes(self) -> None:
        try:
            await self.eyes.warm(self.repo)
        except Exception:  # only ever slower pictures; never the task's problem
            self.log.exception("warming the sandboxed renderer failed")

    async def request_review(self, run: dict, contractor: Contractor, review: dict) -> str:
        """Hand a finished change over: to the owner's review in Approvals, or, when the charter lets the contractor
        merge it on its own (automerge.refusal: its level, the checks, the files), to AutoMerger.run once the run has
        ended. Returns the run's words for the second case, "" for the first."""
        if not self.automerge.refusal(contractor, review, run):
            return (f"Every check passed and it changed only the world's own files, so {contractor.name} is applying it "
                    "on its own: before-and-after pictures first, then the merge, then it tells you (Undo takes it "
                    "back out).")
        self.charter.request_merge(contractor, {"run_id": run["id"], "title": run["title"], **review})
        await self.on_approvals()
        return ""

    def approve_merge(self, approval: dict) -> None:
        payload = approval["payload"]
        if self.publisher is not None and self.publisher.busy == "syncing":
            # GitHub's changes are merging into the same checkout in a worker thread: wait for that to finish.
            raise RetryLater("Merging GitHub's changes first; approve again in a moment.")
        try:
            result = ws_module.merge(self.repo, payload["branch"], payload["sha"], payload["base"], payload["title"],
                                     started_on=payload.get("started_on", ""))
        except ws_module.MergeBlocked as error:
            raise RetryLater(str(error)) from None
        except ws_module.subprocess.CalledProcessError as error:  # e.g. git's index.lock held by another git: try again later
            self.log.warning("merging %s: git failed (%s)", payload["run_id"], error)
            raise RetryLater("Git was busy with this repository, so nothing was merged. Approve again in a "
                             "moment.") from None
        except PolicyError as error:
            self._merge_event(payload["run_id"], {"status": "failed", "detail": str(error),
                                                  **({"conflict": True} if isinstance(error, ws_module.MergeConflict)
                                                     else {})})
            raise ProposalError(str(error)) from None
        # Merged on its own (automerge.py): the run's merge says so, which is what offers Undo.
        auto = {"auto": True} if approval.get("decided_by") == "charter" and payload.get("auto") else {}
        self._merge_event(payload["run_id"], {"status": "merged", **result, **auto, "baking": True,
                                              "detail": f"Merged into {result['into']}. Building the world with it…"})
        asyncio.get_running_loop().create_task(self._bake_merged(payload["run_id"], {**result, **auto}))

    async def _bake_merged(self, run_id: str, result: dict) -> None:
        """The baked world isn't in git, so a merge is only visible once the merged code is baked."""
        try:
            bake = await self.checks.bake_into(self.repo, result["sha"], agora_home() / "runs" / run_id / "merged")
        except Exception as error:  # the merge stands either way; say why the world didn't update
            self.log.exception("baking the merged world failed")
            bake = {"ran": True, "baked": False, "summary": str(error)}
        into = result["into"]
        if bake["baked"]:
            detail = f"Merged into {into}. Your world can load it now."
        elif not bake["ran"]:
            detail = f"Merged into {into}. The world was not rebuilt ({bake['summary']}); bake it yourself to see it."
        else:
            detail = f"Merged into {into}, but the merged world did not bake: {bake['summary'][:400]}"
        run = self.runs.snapshots.get(run_id)
        if run:
            await self.runs.emit(run, {"type": "run.merge", "merge": {"status": "merged", **result, "baking": False,
                                                                     "baked": bake["baked"], "detail": detail}})

    # ---- trying a change before merging -----------------------------------------------------

    def preview(self, run_id: str, notify: Callable[[dict], Awaitable[None]]) -> None:
        """Open the change a run is waiting to merge in its own sandboxed game window, to walk around in.

        It runs from a throwaway copy of the user's branch with exactly the reviewed change applied and
        baked, as the sandboxed copy of Godot: no network (so no Agora server, no approvals), no home
        folder, nothing written outside the copy."""
        run = self.runs.snapshots.get(run_id) or {}
        review = run.get("review") or {}
        if not review or run.get("merge"):
            raise PolicyError("Only a change that is waiting for your review can be tried.")
        if self.previewing:
            raise PolicyError("A preview window is already open. Close it first.")
        tip = ws_module.git(self.repo, "rev-parse", "--verify", "--quiet", f"refs/heads/{review['branch']}^{{commit}}",
                            check=False)
        if tip != review["sha"]:
            raise PolicyError("That change's branch moved or is gone, so there is nothing to try.")
        self.previewing = run_id
        asyncio.get_running_loop().create_task(self._preview(run, review, notify))

    async def _preview(self, run: dict, review: dict, notify: Callable[[dict], Awaitable[None]]) -> None:
        event = {"type": "preview", "run_id": run["id"], "title": run["title"]}
        tree = agora_home() / "previews" / run["id"]
        out = agora_home() / "runs" / run["id"] / "preview"
        try:
            await notify({**event, "state": "opening", "detail": "Opening the change in a sandboxed window…"})
            godot = await asyncio.to_thread(sandbox.sandboxed_godot)
            # Your world as merging would leave it: your branch now, with the change applied and baked.
            merged = await asyncio.to_thread(ws_module.merged_copy, self.repo, review["base"], review["sha"], tree)
            async with godot_turn():
                _, baked, summary = await checks_module.bake(tree, self.repo, out, name="nordic-bake")
                if not baked:
                    raise PolicyError(f"The change did not bake: {summary}")
            await notify({**event, "state": "open", "detail": "The change is open in its own window. Close it to come back."
                          + ("" if merged else " It no longer applies to your branch, so this is the change as the Mason made it.")})
            result = await sandbox.run([str(godot), "--path", str(tree), "--", f"--preview={run['title'][:80]}"],
                                       cwd=tree, out=out, name="preview", writable=[tree],
                                       readable=[self.repo / "assets" / "external"], timeout=PREVIEW_TIMEOUT,
                                       window=True, done_marker="PREVIEW CLOSING")
            final = {**event, "state": "closed",
                     "detail": "The preview closed after 30 minutes." if result.timed_out else "Preview closed."}
        except Exception as error:  # the window is a convenience; say what went wrong and carry on
            self.log.exception("preview failed")
            final = {**event, "state": "failed", "detail": f"Could not open the preview: {error}"}
        finally:
            await asyncio.to_thread(ws_module.remove_detached, self.repo, tree)
            self.previewing = ""
        await notify(final)

    def reject_merge(self, approval: dict) -> None:
        payload = approval["payload"]
        ws_module.discard_branch(self.repo, payload["branch"])
        self._merge_event(payload["run_id"], {"status": "rejected", "detail": "You rejected this change; its branch was deleted."})

    def _merge_event(self, run_id: str, merge: dict) -> None:
        run = self.runs.snapshots.get(run_id)
        if run:
            asyncio.get_running_loop().create_task(self.runs.emit(run, {"type": "run.merge", "merge": merge}))


# ---- the offline test model ---------------------------------------------------------------------

class FakeTaskModel:
    """Scripted stand-in for tests and demos without an API key; says so in everything it writes.

    The lead reads the layout, shares a plan, sends two helpers out in parallel (one looks around,
    one records the task in docs/BUILDER_LOG.md), runs the checks and finishes. A task whose title
    says "ask genesis" asks Genesis a question with two options before the checks. Every step goes
    through the same tools, workspace rules, budget and events as a real run."""

    def __init__(self) -> None:
        self.counter = 0

    def _id(self) -> str:
        self.counter += 1
        return f"toolu_offline_{self.counter}"

    def _use(self, tool: str, **args) -> dict:
        return {"type": "tool_use", "id": self._id(), "name": tool, "input": args}

    async def respond(self, agent_id: str, system, tools, messages) -> Reply:
        await asyncio.sleep(0.8 / speed())
        step = sum(1 for m in messages if m["role"] == "assistant")
        first = messages[0]["content"] if isinstance(messages[0]["content"], str) else ""
        content = self.lead(step, first) if agent_id == "lead" else self.helper(step, first)
        uses = any(b["type"] == "tool_use" for b in content)
        usage = {"input_tokens": 900, "output_tokens": 160, "cache_read_input_tokens": 4000,
                 "cache_creation_input_tokens": 600}
        return Reply(content, "tool_use" if uses else "end_turn", usage, "offline-test")

    def lead(self, step: int, first: str) -> list[dict]:
        title = first.split("\n", 1)[0].removeprefix("Task approved by the user: ").strip()
        if step == 0:
            return [{"type": "text", "text": "[offline test model] Reading the layout."},
                    self._use("read_file", path=LAYOUT, limit=30),
                    self._use("share_plan", plan="[offline test model]\n1. A surveyor looks through the world modules.\n"
                              "2. A scribe records the task in docs/BUILDER_LOG.md.\n3. Checks, then your review.")]
        if step == 1:
            return [self._use("delegate", name="Surveyor", brief="Look through scripts/nordic for the boardwalks' lamps "
                              "and report which function places them. Do not change anything."),
                    self._use("delegate", name="Scribe", brief=f"Record this task in docs/BUILDER_LOG.md: {title}. "
                              "Create the file if it does not exist.")]
        if "ask genesis" in title.lower():  # a question for the user first (questions.py): checks and finish move on
            if step == 2:
                return [self._use("ask_genesis", question="[offline test model] Should the boardwalks' lamps be warm or cool?",
                                  options=["Warm", "Cool"])]
            step -= 1
        if step == 2:
            return [self._use("run_checks")]
        if step == 3:
            return [self._use("finish", summary=f"[offline test model] Recorded \"{title}\" in docs/BUILDER_LOG.md. "
                              "No world change; this run exists to exercise the task pipeline without an API key.")]
        return [{"type": "text", "text": "[offline test model] Done."}]

    def helper(self, step: int, brief: str) -> list[dict]:
        if "BUILDER_LOG" in brief:
            title = brief.split(": ", 1)[1].split(". Create", 1)[0] if ": " in brief else "a task"
            if step == 0:
                return [self._use("write_file", path="docs/BUILDER_LOG.md",
                                  content="# Builder log\n\nTasks recorded by the offline test model.\n\n"
                                          f"- {title} (offline test run)\n")]
            return [{"type": "text", "text": "[offline test model] Wrote docs/BUILDER_LOG.md with the task."}]
        if step == 0:
            return [self._use("list_files", path="scripts/nordic", pattern="boardwalks")]
        if step == 1:
            return [self._use("search", pattern="static func _place", path="scripts/nordic")]
        return [{"type": "text", "text": "[offline test model] The boardwalks' lamps are placed by _place() in "
                 "scripts/nordic/boardwalks.gd. Nothing changed."}]
