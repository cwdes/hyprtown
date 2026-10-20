"""What agents are doing with their tools during a conversation turn, as a record the worlds can see (2026-10-09).

Scheduled work already has records (a job, a mail check, a run, a round), and the world animates an agent only from
records (DECISIONS 149). A chat turn's tool calls had none: an agent could search the web and read a page while the
owner talked to it and nothing in the world moved. This is that record.

One record per agent while a conversation turn of its is using its tools: it starts when the turn's first tool call
starts (a turn that only talks makes none) and ends when the turn ends, however it ends. Inside it, `tool` names the
call running now ("" between calls, while the model reads what came back and writes), and `steps` lists the calls this
turn has finished, oldest first. Kept in memory only (never written to disk): a server that restarts has no turn
running. Every change is broadcast to every world as {"type": "activity", "items": [...]}, and sent on connect.

Nothing here decides anything or reaches a model: `detail` is a few words from the call's own arguments (the search's
words, a page's site, a ticker), cut short, for the world's screens and the chat; pages that show it escape it."""
from __future__ import annotations

import logging
import time
from datetime import datetime, timezone
from typing import Awaitable, Callable
from urllib.parse import urlsplit

Emit = Callable[[dict], Awaitable[None]]

# tool -> (action, label): the action is one plain word the world picks a place and a pose by
# (docs/plans/agent-actions.md); the label is what a screen or a toast says.
ACTIONS: dict[str, tuple[str, str]] = {
    # reading the web (web_tools.py)
    "search_web": ("search", "Searching the web"),
    "read_page": ("read", "Reading a page"),
    "company_filings": ("filings", "Reading company filings"),
    "company_financials": ("filings", "Reading the financials"),
    # the Mailman (mail.py)
    "read_mail": ("mail", "Reading the mail"),
    "important_mail": ("mail", "Going through the important mail"),
    "read_message": ("mail", "Reading a letter"),
    "propose_tidy": ("sort", "Drafting a tidy-up"),
    "draft_email": ("mail", "Drafting an email"),
    "saved_records": ("read", "Looking at the saved records"),
    # the Analyst (lab.py)
    "project_status": ("status", "Reading the project's status"),
    "read_project_file": ("read", "Reading a project file"),
    "read_world_file": ("read", "Reading the world's code"),
    "search_world": ("read", "Looking through the world's code"),
    "world_status": ("read", "Looking at recent changes"),
    "show_commit": ("read", "Looking at a change"),
    "propose_project_task": ("propose", "Writing up a task"),
    # Genesis, Builder and everyone (agent.py)
    "agora_status": ("status", "Looking over Hyprtown"),
    "ask_contractor": ("ask", "Asking a colleague"),
    "post": ("talk", "Posting on the board"), "say": ("talk", "Writing in a board item's log"),
    "read_log": ("read", "Reading a board item's log"), "assign": ("propose", "Handing a board item over"),
    "steer": ("talk", "Steering a board item"),
    "council_convene": ("talk", "Convening the council"),
    "propose_task": ("propose", "Writing up a task"),
    "ask_builder": ("propose", "Writing up a task for the Mason"),
    "propose_contractor": ("propose", "Drafting a new agent"),
    "remember": ("notebook", "Writing in its notebook"),
    "forget": ("notebook", "Crossing out a note"),
    "make_explainer": ("explain", "Making an explainer"),
    "watch": ("watch", "Setting a watch"),
    "start_job": ("propose", "Writing up a job"),
    "delegate_job": ("propose", "Writing up a job for a colleague"),
    "cancel_watch": ("watch", "Cancelling a watch"),
}
DEFAULT = ("tool", "Working")
DETAIL_CHARS = 80
STEPS_KEPT = 12


def action_of(tool: str) -> tuple[str, str]:
    return ACTIONS.get(tool, DEFAULT)


def detail_of(tool: str, args: object) -> str:
    """A few words about the call from its own arguments: the search's words, the page's site, the company. Never a
    whole argument, never anything for the tools that write (a note's text, a task's brief)."""
    if not isinstance(args, dict):
        return ""
    if tool == "search_web":
        words = args.get("query")
    elif tool == "read_page":
        url = str(args.get("url") or "")
        try:
            words = urlsplit(url).hostname or ""
        except ValueError:
            words = ""
        words = words.removeprefix("www.")
    elif tool in ("company_filings", "company_financials"):
        words = args.get("company")
    elif tool == "read_mail":
        words = args.get("what")
    elif tool == "agora_status":
        words = args.get("focus")
    elif tool == "read_project_file":
        # The file's path in the project (the Analyst walks to the wall screen that shows it, DECISIONS 167).
        words = args.get("path")
    else:
        return ""
    text = " ".join(str(words or "").split())
    return text if len(text) <= DETAIL_CHARS else text[:DETAIL_CHARS - 1].rstrip() + "…"


def now_iso() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


class Activity:
    """The live records: agent id -> its turn's record. `broadcast` sends one payload to every world."""

    def __init__(self, broadcast: Emit | None = None) -> None:
        self.broadcast = broadcast
        self.items: dict[str, dict] = {}
        self.counter = 0

    def snapshot(self) -> dict:
        return {"type": "activity", "items": [dict(record, steps=list(record["steps"]))
                                              for record in self.items.values()]}

    def of(self, agent_id: str) -> dict | None:
        return self.items.get(agent_id)

    async def started(self, agent_id: str, tool: str, args: object, channel: str = "world") -> None:
        """A tool call of `agent_id`'s turn starts: the record opens if this is the turn's first, and names the call."""
        record = self.items.get(agent_id)
        if record is None:
            self.counter += 1
            record = {"agent_id": agent_id, "turn": f"turn-{int(time.time())}-{self.counter}", "channel": channel,
                      "since": now_iso(), "steps": []}
            self.items[agent_id] = record
        action, label = action_of(tool)
        record.update(state="tool", tool=tool, action=action, label=label, detail=detail_of(tool, args),
                      started=now_iso())
        await self.send()

    async def ended(self, agent_id: str, tool: str, error: bool) -> None:
        """The call is over: it joins the turn's steps, and the record says the turn is between calls."""
        record = self.items.get(agent_id)
        if record is None:
            return
        action, label = action_of(tool)
        record["steps"].append({"tool": tool, "action": action, "label": label, "detail": record.get("detail", "")
                                if record.get("tool") == tool else "", "error": bool(error), "at": now_iso()})
        del record["steps"][:-STEPS_KEPT]
        record.update(state="thinking", tool="", started=now_iso())
        await self.send()

    async def turn_over(self, agent_id: str) -> None:
        """The turn ended (answered, failed or cancelled): its record goes."""
        if self.items.pop(agent_id, None) is not None:
            await self.send()

    async def send(self) -> None:
        if self.broadcast is None:
            return
        try:
            await self.broadcast(self.snapshot())
        except Exception:  # a world that went away mid-send must not end the turn
            logging.getLogger("agora").exception("sending the activity record failed")


async def tracked(activity: Activity | None, agent_id: str, tool: str, args: object, channel: str,
                  call: Callable[[], Awaitable]):
    """Runs `call` (one tool call) inside the record: started before, ended after, whatever happens."""
    if activity is None:
        return await call()
    await activity.started(agent_id, tool, args, channel)
    result = None
    try:
        result = await call()
        return result
    finally:
        await activity.ended(agent_id, tool, result is None or bool(getattr(result, "is_error", False)))
