"""WebSocket server on localhost that the Godot client connects to.

Protocol (JSON text frames). The client's first message must be
{"type": "auth", "token": <contents of AGORA_HOME/sidecar.token>}.

client -> server
    {"type": "open", "contractor_id"}
    {"type": "say", "contractor_id", "text", "request_id", "voice"?, "speak"?, "engine"?}
                                                              voice: the user said it aloud (push-to-talk; the turn's
                                                              context says so); speak: read a summary of the reply
                                                              aloud afterwards (voice/service.py), with `engine`
                                                              "local" (the default) or "cloud"
    {"type": "voice", "action", ...}                          push-to-talk: recordings, transcription, addressing and
                                                              speaking replies (voice/service.py says each)
    {"type": "forget", "contractor_id", "number"}
    {"type": "resolve", "approval_id", "decision": "approve" | "reject"}
                                                              a high-stakes approve (outside.approval_stakes) decides
                                                              nothing here: it is confirmed outside the game, and
                                                              the approval says so ("confirm_outside", "outside");
                                                              so are "phone" "pair" and "repo" "publish"/"sync"
                                                              approving a task.start begins real work (tasks.py);
                                                              approving a task.merge merges the reviewed commit
    {"type": "answer", "question_id", "option"? | "text"?}    the user answers a question that waits for them
                                                              (questions.py): an option's index or their own words
    {"type": "start_sample_run", "contractor_id"}             scripted, labelled sample run
    {"type": "cancel_run", "run_id"}
    {"type": "explainer_demo", "kind": "bars"|"tokens"}       the offline test server only (--fake): an explainer in
                                                              illustration mode, chalk and "not your data"
                                                              (explainers.py); a live server refuses it
    {"type": "errand_demo"}                                   the offline test server only: a sample records delivery
                                                              and the Mailman's errand to the Lab (errands.py)
    {"type": "preview", "run_id"}                             open a change waiting for review in its own
                                                              sandboxed game window
    {"type": "find", "action": "waiting"|"delivered"|"unseen"|"shown"|"previewed"|..., "id", "how"?}
                                                              an agent came to find the user (presence.py)
    {"type": "subject_opened", "subject": "job:…"|"card:…"|"question:…", "ids"?: [find ids]}   the user opened a
                                                              job's page, a card or a question: its finds (those the
                                                              world knew of) are delivered, nothing settled
    {"type": "watches", "action": "cancel", "id"}             the user cancels a watch (watches.py)
    {"type": "presence", "idle_seconds", "place"?, "busy"?}   how long since the user last touched the world (on
                                                              input, throttled): away, Genesis messages the phone
    {"type": "phone", "action": "pair"|"cancel"|"unpair"|"test"|"settings", ...}   the phone relay (relay.py);
                                                              settings also take "brief": {"on"?, "at"?: "HH:MM"},
                                                              the morning brief (brief.py)
    {"type": "mail_check"}                                    read the inbox now (mail.py); the user's click
    {"type": "mail_setup", "address", "check_every_minutes"?} the world's setup form writes AGORA_HOME/mail.json
    {"type": "mail_propose", "unsubscribe": [list keys]}      the Mailman drafts a tidy-up: the promotions in
                                                              the inbox and the lists the user picked, filed as a
                                                              mail.tidy approval that waits for the user
    {"type": "mail_seen", "uids": [...]}                      the user saw these important messages in the Mail tab
    {"type": "foia_track", "case_id"}                         the user tracks a public-records case (foia.py): the
                                                              Mailman may then save its records for the Lab
    {"type": "repo", "action": "refresh"}                     check GitHub now (publish.py): fetch, then ahead/behind
    {"type": "repo", "action": "publish", "sha", "remote_sha"}   the user's own click: push exactly sha, only if GitHub
                                                              still has remote_sha (fast-forward only). A mismatch
                                                              refuses and answers with the refreshed repo snapshot
                                                              and a "notice"
    {"type": "repo", "action": "sync", "sha", "remote_sha"}   the user's own click: merge exactly GitHub's remote_sha
                                                              into the branch at sha (fast-forward or a merge
                                                              commit, never a rebase), under the same checks as a
                                                              repo.sync request; refused likewise
    {"type": "restart", "cancel"?}                            restart once nothing is running (lifecycle.py), or
                                                              call a waiting restart off
    {"type": "genesis", "action": "settings", "caps": {"oversight"?, "phone_chat"?}}
                                                              the user changes Genesis' daily caps (oversight.py);
                                                              unknown names and bad values change nothing
    {"type": "builder", "action": "settings", "engine"?: "claude_code"|"api"|"auto",
     "caps"?: {"max_turns"?, "max_minutes"?}}                 Builder's engine and its per-run caps (claude_code.py)
    {"type": "builder", "action": "refresh"}                  look for Claude Code again (About opened)
    {"type": "models", "action": "settings", "agent_id", "purpose": "chat"|"background", "model": id|null}
                                                              the user picks an agent's model in About (models.py);
                                                              null goes back to data/models.json's default
    {"type": "permissions", "action": "preview", "changes": [{"contractor_id", "capability", "level"} |
     {"contractor_id", "budget": {"usd_per_day"?, "tasks_per_day"?}}]}
                                                              the Permissions page (DECISIONS 140): checked, answered to
                                                              this world alone with exactly what would change and a token
    {"type": "permissions", "action": "confirm", "token"}     the user confirmed that preview: applied as "you", logged.
                                                              One that raises anything is confirmed outside the game
                                                              instead (outside.py): answered with state "outside"
    {"type": "permissions", "action": "cancel"|"history", "token"?}
    {"type": "reports_read", "ids": [...]}                    the user saw these reports
    {"type": "undo_change", "run_id"}                         the user pressed Undo on a change merged on its own
                                                              (automerge.py; a Lab run's, lab_merge.py); by voice,
                                                              "Builder, undo that" to Builder (or the Lab lead)
    {"type": "genesis", "action": "rounds", "on"?, "every_minutes"?}   pause or resume Genesis' rounds, at most how
                                                              often (rounds.py)
    {"type": "genesis", "action": "round_now"}                one round now (About's button)
    {"type": "board", "action": "open"|"post"|"say"|"steer"|"extend"|"stop", ...}
                                                              the task board (board.py, DECISIONS 201): an item
                                                              whole with every entry, or the owner's own post or
                                                              entry (board.py says each)
    {"type": "chart", "id", "in"}                             a chart and its picture for where its card shows (the
                                                              agent whose chat it is in, or "board"): a private one
                                                              outside its lane counts only (charts.py, DECISIONS 203)
    {"type": "sec_contact", "value"}                          the owner's contact email for the SEC from About → SEC
                                                              EDGAR ("" clears it; anything else changes nothing)
    {"type": "lab", "action": "refresh" | "seen"}               the Project Lab (lab.py): look at the project again now,
                                                              or mark what changed as seen
    {"type": "jobs", "action": "stop", "id"}                  the owner stops a job and its run (jobs.py)
    {"type": "triggers", "action": "pause"|"resume", "id"}    the owner pauses or resumes a standing trigger (triggers.py)
    {"type": "terminal", "action": "show", "rect": [x, y, w, h], "window": [w, h]} | {"type": "terminal", "action": "hide"}
                                                              the Workshop's terminal (terminal.py,
                                                              DECISIONS 274): lay the owner's own terminal window over
                                                              the glass (rect: the glass in the game window's pixels),
                                                              checked against the window of the process holding this
                                                              connection; or hide it. Nothing here reaches its input
HTTP GET /confirm/<code> and /confirm/<code>/yes                a one-time confirmation outside the game, in the owner's
                                                              own browser (outside.py)
Unix socket $XDG_RUNTIME_DIR/agent-agora/confirm-<port>.sock    the confirm key (outside.Shortcut, confirm_key.py;
                                                              DECISIONS 272): "confirm\n" from a peer of the same user
                                                              that isn't Godot confirms the one confirmation waiting;
                                                              never reached over the world's connection
server -> client
    {"type": "ready", "live", "demo", "model", "contractors": [ids], "commit", "screens"}
                                                              demo: sample runs allowed (--fake or AGORA_DEMO=1)
                                                              commit: the checkout's commit it started on; screens:
                                                              where the agent screens' pages are (screens.py), with
                                                              this run's key: for this world's browser alone
    {"type": "server", ...Lifecycle.status()}                 after ready, and broadcast when it changes: pid, start,
                                                              how it was started, commit, login item, API key state,
                                                              code changed since, restart waiting or now, log path
    {"type": "charter", ...Charter.snapshot()}                broadcast on change
    {"type": "approvals", "pending", "items": [...]}          broadcast on change; a high-stakes pending item says why
                                                              ("confirm_outside"), how once offered ("outside"), and the
                                                              confirm key's name once it is set up ("confirm_key")
    {"type": "runs", "items": [...]}                          recent runs, on connect
    {"type": "run", ...runs.apply() snapshot}                 broadcast on every run event (tasks add usage,
                                                              branch, review and merge)
    {"type": "explainer", ...}                                an explainer to build on its maker's table
                                                              (explainers.py); for now only the --fake demo's
    {"type": "preview", "run_id", "title", "state": "opening"|"open"|"closed"|"failed", "detail"}   broadcast
    {"type": "repo", "state", "detail", "branch", "remote", "url", "sha", "remote_sha", "ahead", "behind", "commits",
     "incoming", "files", "touches", "warning", "fetched_at", "fetch_error", "busy", "last", "sample", "notice"?}
                                                              main and GitHub (publish.py), on connect (cached: no
                                                              git) and whenever it changes
    {"type": "since", "reason", "since", "until", "health": [...], "jobs": [...], "items": [...], "needs", "waiting",
     "questions_waiting", "spend", "gaps"}                    on connect, to a world that comes back when no other is
                                                              here ("closed"), and to the worlds when the owner comes
                                                              back to an open one after being away ("idle"): what the
                                                              records say happened meanwhile, by job, health first
                                                              (away.py, DECISIONS 258). Not sent when nothing did
    {"type": "phone", "state", "detail", "pairing"?, "chat"?, "last", "settings", ...}
                                                              on connect and whenever it changes (relay.py)
    {"type": "phone_sent", "approval_id", "kind", "requested_by"}   broadcast when Genesis has just sent a request to
                                                              the phone while a world is open (the user is idle)
    {"type": "consult", "from", "to", "state": "asking"|"done"|"failed"}
                                                              broadcast when Genesis starts and ends asking a
                                                              contractor that reports to it (consult.py), in a
                                                              conversation or while it triages a question
                                                              (questions.py)
    {"type": "questions", "waiting", "items": [...]}          questions up the org chart (questions.py), on connect
                                                              and whenever one changes; "waiting" counts those
                                                              waiting for the user
    {"type": "mail", "status": {"state", "detail", "address", ...}, "counts", "important", "lists", "tidy", ...,
     "notice"?}                                               the mail desk, on connect and whenever it changes;
                                                              "notice" only to the world whose request it refuses
    {"type": "builder", "engine", "chosen", "cli", "note", "caps", "date", "runs_today", "limit"}
                                                              which engine Builder's next task runs on and why, the
                                                              CLI's state, the caps, today's Claude Code runs and a
                                                              subscription limit hit (claude_code.py): on connect and
                                                              whenever one changes
    {"type": "chart", "id", "in", "chart", "names", "png"} | {"type": "chart", "id", "in", "missing"} |
    {"type": "charts", "latest"}
                                                              a chart asked for; who made the newest (charts.py)
    {"type": "board", "items", "live"} | {"type": "board_item", ...} | {"type": "board_entry", "item", "entry"} |
     {"type": "board_refused", "id", "message"}
                                                              the task board (board.py): on connect and on change;
                                                              one item whole when asked; each new entry
    {"type": "rounds", "settings", "items", "running"} | {"type": "round", "id", "action", "to", ...}
                                                              Genesis' rounds (rounds.py): on connect and on change;
                                                              a round that did something (Genesis walks to `to`)
    {"type": "genesis", "date", "caps", "spent", "left", "by_purpose"}
                                                              what Genesis spent today on its own initiative and its
                                                              caps (oversight.py), on connect and whenever it changes
    {"type": "models", "agents": [{"id", "name", "chat", "background", "chat_default", "background_default"}],
     "choices": [{"id", "label"}], "prices": {id: {"input", "output", "cache_read", "long"?}}}
                                                              each agent's models and their list prices (models.py),
                                                              after ready and whenever one changes
    {"type": "budgets", "date", "agents": {id: {"budget", "usd", "tasks", "reached"}}}
                                                              each contractor's daily budget and today's use (budgets.py),
                                                              on connect, after each turn and with every approvals change
    {"type": "reports", "unread", "items": [{"id", "at", "contractor_id", "capability", "approval_id", "text", "read"}]}
                                                              what contractors did on their own at "Do and tell me"
                                                              (reports.py), on connect and with every approvals change
    {"type": "permissions", "state": "preview"|"saved"|"refused"|"unchanged"|"history", "token"?, "changes"?,
     "detail"?, "history"?}                                   the Permissions page's answers; "saved" goes to every world
    {"type": "history", "contractor_id", "messages": [{"role", "text"} | {"role": "event", "tool", "text", "error"}],
     "notes": [...], "busy", "reports" (on open: its latest reports),
     "chat_spend_today": {"date", "usd", "turns", "all_usd", "all_turns"}}
                                                              what conversations cost today at list prices: with
                                                              this contractor, and with all of them (spend.py).
                                                              Also broadcast for Genesis around a turn the user
                                                              texted from the phone (busy true, then false)
    {"type": "status", "request_id", "state": "running"}
    {"type": "delta", "request_id", "contractor_id", "text"}
    {"type": "tool", "request_id", "contractor_id", "tool", "text", "error"}
                                                              a tool's result during a reply, where it happened (the
                                                              chat's event chip; "event" entries in history after)
    {"type": "memory", "contractor_id", "notes": [...]}
    {"type": "done", "request_id", "contractor_id", "stop_reason", "chat_spend_today"}
    {"type": "error", "request_id"?, "message"}
    {"type": "sec_contact", "value", "notice"?}               the owner's SEC contact email (webread.sec_contact): on
                                                              connect and after a save; "notice" (to the sender only)
                                                              says why an entry wasn't saved
    {"type": "lab", "state", "project", "dashboards", "board", "foia", "findings", "intake", "changed", "run", ...}
                                                              the Project Lab's view of the data project, from its files
                                                              (lab.py): on connect and whenever they change
    {"type": "activity", "items": [{"agent_id", "turn", "channel", "since", "state": "tool"|"thinking", "tool",
     "action", "label", "detail", "started", "steps": [{"tool", "action", "label", "detail", "error", "at"}]}]}
                                                              agents using their tools in a conversation turn
                                                              (activity.py): on connect and on every change; a record
                                                              lasts from the turn's first tool call to its end
    {"type": "watches", "items", "settings", "judge_spent_today"}   what agents keep an eye on for the user (watches.py)
    {"type": "jobs", "items": [...newest first], "live"}      jobs (jobs.py): each one's goal, plan, limits, runs, state
                                                              and outcome, on connect and whenever one changes
    {"type": "triggers", "items"}                             agents' standing triggers (triggers.py): each one's event,
                                                              what it starts, whether it's paused or why it can't fire
    {"type": "errands", "items": [...newest first]}           agents walking to each other (errands.py): from, to,
                                                              purpose, state, travel, the lines said; the world walks
                                                              the live ones, on connect and whenever one changes
    {"type": "finds", "items", "owner"}                       agents coming to find the user, and how each went
                                                              (presence.py): the world walks the ones "coming" and
                                                              drops the "withdrawn"; each names its subject and class
    {"type": "terminal", "available", "why", "state": "hidden"|"shown", "reason", "focused", "sessions",
     "sessions_known", "sessions_note", "answer"?, "detail"?}
                                                              the Workshop's terminal (terminal.py): whether
                                                              it can be laid on the glass here (why not), shown or
                                                              hidden and why ("focus", "moved", "closed"...), and Claude
                                                              Code's sessions for the glass (`claude agents --json`); on
                                                              connect and on change; "answer" only to the world that asked
    {"type": "voice" | "heard" | "voice_reply" | "voice_audio", ...}   voice (voice/service.py): its state on connect
                                                              and when asked, what a recording said and who it was
                                                              said to, and a reply spoken, only to the world that
                                                              spoke
"""
from __future__ import annotations

import argparse
import asyncio
import contextlib
import errno
import hmac
import json
import logging
import os
import secrets
import socket
import sys
import time
from typing import Callable

import anthropic
from websockets.asyncio.server import ServerConnection, serve
from websockets.datastructures import Headers
from websockets.exceptions import ConnectionClosed
from websockets.http11 import Request, Response

from . import budgets, credentials, lifecycle, loginitem, models, outside, oversight, reports, spend
from .agent import BUILDER, FILES_AFTER_READING, MODEL, ClaudeAgent, FakeAgent, api_error_text
from . import away as away_records
from .away import Away
from .brief import Brief
from .charter import RIGHT_HAND, Charter, ProposalError
from .display_names import shown_snapshot
from .checkins import Checkins
from .mail import MailDesk
from .phone_chat import MAX_QUEUED as PHONE_QUEUE, Texting, cap_text
from .questions import QuestionError, QuestionLine, Questions
from .publish import Publisher
from .relay import ACTIVE_SECONDS, Relay
from .web_tools import WebTools
from . import webread
from .lab import LabDesk
from .lab_tasks import ALLOW_SITES, SOURCE as LAB_SOURCE, ProjectRunners
from .desks import Desks  # project desks (projects.py, DECISIONS 176): the Lab first, then each project the owner adds
from .previews import Previews  # a project's live preview on its screen (DECISIONS 205)
from . import projects
from .runs import Runs, demo_mode
from .screens import HEADERS as SCREEN_HEADERS, ScreenPages
from .store import ContractorStore, agora_home, display_history, write_token
from .tasks import TaskRunner
from .voice.cloud import CloudOpenAI
from .board import Board  # the task board and the agent log (DECISIONS 201)
from .board_turns import Conversations, context_lines as board_lines  # agents woken by entries addressed to them
from .board_checks import (DriftWatcher, JobGrader, Supervisor,  # done checked, supervision on hard signals, drift
                           Verifier)
from .rounds import Rounds  # Genesis' rounds (DECISIONS 143)
from .stale_cards import StaleCards  # cards whose subject ended are withdrawn (DECISIONS 259)
from .presence import OwnerPresence  # agents come to find the owner (DECISIONS 150)
from .watches import Watches  # "tell me when…" (DECISIONS 150)
from .activity import Activity  # chat turns' tool calls, seen in the world (activity.py)
from .jobs import JobError, Jobs  # one request, one approval, worked to an outcome (jobs.py, DECISIONS 159)
from .triggers import Triggers  # an event starts an agent's own job, without a card (triggers.py)
from .errands import ErrandError, Errands  # agents walking to each other along routes (errands.py, DECISIONS 166)
from .council import (AfterReading, Council, CouncilError, CouncilLine,  # the owner's council (DECISIONS 189, 192)
                      DoIt, DoItAfterReading)
from .charts import Charts  # make_chart: every value checked against its record (DECISIONS 203)
from .reach import Reach  # Genesis' reach: reading back, the phone, pictures, steering (DECISIONS 197)
from .terminal import Terminal  # the Workshop's terminal: the owner's own window over the glass (274)
from . import explainers
from .voice.service import Voice
from .workspace import PolicyError

log = logging.getLogger("agora")
MERGE_RETRY = 30.0  # seconds between looks for a change waiting on a clean checkout (retry_merges)


class NoKeyAgent:
    """The live model without an API key: nothing is sent to the API, and each request says how to add the key."""

    async def turn(self, contractor, store, text, emit, channel="world") -> str:
        raise credentials.NoApiKey(credentials.missing_text())

    async def one_shot(self, *args, **kwargs) -> dict:
        raise credentials.NoApiKey(credentials.missing_text())

    async def complete(self, *args, **kwargs) -> dict:
        raise credentials.NoApiKey(credentials.missing_text())


class NoKeyTaskModel:
    """Stands in for the task model when there is no key: a task approved meanwhile fails saying why."""
    model = MODEL

    async def respond(self, *args, **kwargs):
        raise credentials.NoApiKey(credentials.missing_text())


class Sidecar:
    def __init__(self, token: str, fake: bool):
        self.token = token
        self.fake = fake
        self.charter = Charter()
        self.busy: set[str] = set()
        self.clients: set[ServerConnection] = set()
        # Sample runs only in a demo (--fake, or AGORA_DEMO=1): never among the owner's real work (DECISIONS 159).
        self.runs = Runs(self.broadcast, demo=fake or demo_mode())
        # The agent screens' pages (screens.py): documents made from run records, read by the world's browser in its
        # own `agents` profile over plain HTTP on this port, behind a key only an authenticated world is given.
        self.pages = ScreenPages(self.runs, live=not fake, name_of=self.contractor_name)
        # Snapshots a world gets after all the older ones (tests pin the order of those): the right-hand features
        # add theirs here.
        self.greeters: list[Callable[[], dict]] = [oversight.snapshot]
        key = credentials.current()
        no_key = not fake and key is not None and not key.present
        self.tasks = TaskRunner(self.runs, self.charter, fake, on_approvals=self.broadcast_changes,
                                model=NoKeyTaskModel() if no_key else None)
        # Builder's engine (claude_code.py): the owner's Claude Code or the API. Its state goes to every world, and
        # again when a task starts or ends (today's runs, a subscription limit hit).
        self.runs.watch(self.builder_observe)
        asyncio.get_running_loop().create_task(self.refresh_builder(force=True))
        self.mail = MailDesk(self.charter, fake, self.broadcast, on_approvals=self.broadcast_changes)
        self.agent = NoKeyAgent() if no_key else (FakeAgent if fake else ClaudeAgent)(
            self.charter, recent_work=self.tasks.recent_work, runs=self.runs, mail=self.mail)
        # Consults (consult.py) show in every world from their records: Genesis asking a contractor, then done.
        self.agent.broadcast = self.broadcast
        # When a world was last here, and this server's heartbeat: "while you were away" (away.py).
        self.away = Away(self.runs, self.charter)
        self.heartbeat = asyncio.get_running_loop().create_task(self.away.keep_time(lambda: bool(self.clients)))
        # Genesis' line to the user's phone; every approval passes through it (Charter.watch).
        self.relay = Relay(self.charter, self.runs, fake, self.broadcast, self.decided, builder=self.tasks.engine.snapshot)
        # Decisions outside the game (outside.py, DECISIONS 182): the high-stakes ones the world's connection may only ask
        # for; the owner confirms them on the desktop (a notification, or a one-time page in their own browser) or the
        # phone. The offline test server reaches no desktop: its codes stay in a recorder the tests read.
        self.port = 8765
        self.outside = outside.Confirmations(
            outside.Recorder(agora_home() / "outside_codes.json") if fake else
            outside.Desktop(lambda code: f"http://127.0.0.1:{self.port}/confirm/{code}"),
            on_change=self.outside_changed)
        self.relay.code_in_world = not self.outside.on
        self.relay.outside_note = lambda: (self.outside.waiting("phone:pair") or {}).get("how", "")
        # The confirm key (outside.Shortcut, DECISIONS 272): started by run() once the port is this server's.
        self.shortcut: outside.Shortcut | None = None
        # Important mail goes to Genesis' line too: the phone while you are away, the world while you are here.
        self.mail.relay = self.relay
        self.life = lifecycle.Lifecycle(self, fake)
        # Questions up the org chart: Builder asks Genesis mid-task; Genesis answers or brings it to the user.
        self.questions = Questions(self.charter, self.runs, self.agent, self.broadcast)
        self.away.questions = self.questions  # questions brought to you while you were away are in the digest
        self.tasks.questions = self.questions
        self.question_line = QuestionLine(self.relay, self.questions)
        self.relay.add_part(self.question_line)
        self.greeters.append(self.questions.snapshot)
        if getattr(self.agent, "roster", None) is not None:
            self.agent.roster.questions = self.questions
            self.agent.roster.where = self.where_decided  # each waiting card's channels, for Genesis (roster.py)
        # Genesis checks in on Builder's tasks at their milestones (checkins.py): it hears each run event first.
        self.checkins = Checkins(self.charter, self.runs, self.agent, self.relay, self.broadcast)
        self.runs.watch(self.checkins.observe)
        # Texting Genesis from the phone (phone_chat.py): a Genesis turn per text, run off Telegram's poll loop.
        self.texting = Texting(self.relay, self.converse_from_phone, is_busy=lambda: RIGHT_HAND in self.busy)
        self.relay.add_part(self.texting)
        # The morning brief: Genesis texts where things stand at the user's time, from records (brief.py).
        self.relay.add_part(Brief(self.relay, runs=self.runs, charter=self.charter, mail=self.mail, away=self.away,
                                  repo_status=lambda: (self.publisher.snapshot() if getattr(self, "publisher", None)
                                                       else None),
                                  waiting_questions=lambda: (self.questions.waiting() if getattr(self, "questions", None)
                                                             else []),
                                  jobs=lambda: (list(self.jobs.items) if getattr(self, "jobs", None) else [])))
        # Publishing to GitHub after merges (publish.py): requests filed in Builder's name, decided by the user.
        self.publisher = Publisher(self.charter, self.runs, fake, self.broadcast, self.broadcast_changes,
                                   repo=self.tasks.repo, relay=self.relay)
        self.tasks.publisher = self.publisher
        self.runs.watch(self.publisher.observe)
        self.tasks.publisher = self.publisher
        self.greeters.append(self.publisher.snapshot)
        # The user's own web browser is the world's (scripts/browser/, the Browser panel included, DECISIONS 123): the
        # headless Chrome this server once streamed to the worlds (browser.py, DECISIONS 55) is retired.
        # Voice (voice/service.py): it transcribes and speaks for the world that talks, and never starts a turn itself.
        # Cloud speech (voice/cloud.py) only on a live server; the offline test server never reaches out.
        self.voice = Voice(self.charter, self.send, cloud=None if fake else CloudOpenAI())
        self.greeters.append(self.voice.snapshot)
        self.greeters.append(self.tasks.engine.snapshot)  # Builder's engine, last: the older greetings keep their order
        # Trust levels (DECISIONS 140): each contractor's daily budget and today's use, and the reports of what
        # contractors did on their own at "Do and tell me". Changes to levels wait for the owner's confirmation.
        self.greeters += [budgets.snapshot, reports.snapshot]
        # Each agent's models for chat and background work, and their prices (models.py, DECISIONS 141).
        self.greeters.append(self.models_snapshot)
        self.permission_previews: dict[str, tuple[object, list[dict], float]] = {}
        # The task board (board.py, DECISIONS 201): work posted, claimed and tracked, one log per item; an entry
        # addressed to an agent wakes it for a background turn (board_turns.py). Genesis makes its rounds (rounds.py):
        # after
        # every older greeting.
        self.board = Board(self.charter, self.broadcast, fake=fake)
        self.conversations = Conversations(self.board, self.charter, self.agent, fake=fake)
        self.agent.board = self.board
        self.away.board = self.board
        self.texting.board = self.board  # /board and /job from the phone: fixed templates (phone_chat.py)
        self.rounds = Rounds(self.charter, self.runs, self.agent, self.board, self.round_news, mail=self.mail,
                             questions=self.questions, on_approvals=self.broadcast_changes, fake=fake)
        self.away.rounds = self.rounds
        self.agent.context_extra = self.rounds.context_lines
        self.greeters += [self.board.snapshot, self.rounds.snapshot]
        # The web's reader (web_tools.py): what holders of web.read search and read through, read-only, and the
        # council's research too; the owner's SEC contact email for it (About → SEC EDGAR).
        self.web_tools = WebTools(fake)
        self.web_tools.agent = self.agent
        self.agent.web_tools = self.web_tools
        self.greeters.append(self.sec_contact_snapshot)
        # The Project Lab (lab.py, lab_tasks.py, DECISIONS 148): the owner's data project read for the lab's screens and
        # board, the Mailman's drop, and the Lab lead's Claude Code tasks on the project. It shows nothing until the
        # charter names the Lab lead, and its tasks wait for the project's place on the workspace allowlist.
        self.lab = LabDesk(self.charter, fake, self.broadcast, runs=self.runs)
        # Every project desk's runner (lab_tasks.ProjectRunners): the Lab's, then one per project the owner added; each
        # desk's tasks run under its own registry entry (projects.py, DECISIONS 176).
        self.lab_tasks = ProjectRunners(self.runs, self.charter, fake, self.broadcast_changes, self.tasks.engine)
        self.lab_tasks.ask_through(self.questions)  # a desk's runs may ask Genesis (DECISIONS 227); never the Lab's
        self.lab_tasks.recover()
        self.lab.tasks = self.lab_tasks
        self.desks = Desks(self.charter, self.lab, tasks=self.lab_tasks, runs=self.runs, broadcast=self.broadcast)
        # A project's live preview (previews.py, DECISIONS 205): built in the sandbox, served at its own address.
        self.previews = Previews(on_change=self.desks.broadcast)
        self.desks.previews = self.previews
        self.agent.lab = self.desks  # each agent reads and works at its own desk
        self.pages.lab = self.lab
        self.runs.watch(self.lab.observe)
        self.runs.watch(self.desks.observe)
        self.greeters.append(self.lab.snapshot)
        self.greeters.append(self.desks.snapshot)
        # Adding a project: one card (project.add) with the exact entry and a dry run of its checks; approving it writes
        # the owner's registry and creates the desk's agent. Always waits for the owner (projects.ProjectAdds).
        self.project_adds = projects.ProjectAdds(self.charter, on_approvals=self.broadcast_changes,
                                                 on_added=self.desk_added, fake=fake)
        # Starting a project that doesn't exist yet, from a conversation with Genesis (project.new, DECISIONS 188): one
        # card, confirmed outside the game; approving makes ~/Projects/<id> with a tiny scaffold, adds the desk and
        # starts its agent's first job.
        self.project_starts = projects.ProjectStarts(self.charter, on_approvals=self.broadcast_changes,
                                                     on_started=self.project_started)
        # A desk asking for sites its code may download from or API keys its scripts may use (project.access, DECISIONS
        # 222): one card, confirmed outside the game; approving writes the desk's entry.
        self.project_access = projects.ProjectAccess(self.charter, on_approvals=self.broadcast_changes)
        # "Tell me when…" (DECISIONS 150): where the owner is and agents coming to find them (presence.py), and the
        # watches that bring them news, noticed by server code from every broadcast record (watches.py).
        self.presence = OwnerPresence(self.charter, self.relay, self.broadcast, fake=fake)
        self.presence.on_delivered = self.found
        self.publisher.presence = self.presence  # a publish made on its own is told as a tell notice (DECISIONS 272)
        # A find the phone never got goes to Missed; one sent is marked; one settled meanwhile isn't sent (DECISIONS 256).
        self.relay.on_unsent, self.relay.on_sent = self.presence.unsent, self.presence.sent
        self.relay.wanted = self.presence.wanted
        self.questions.listeners.append(self.presence.question_changed)  # an answered question settles its finds
        self.question_line.on_sent = self.presence.carried_by_question  # a job's question went to the phone as itself
        self.presence.question_phoned = lambda question_id: question_id in self.question_line.records
        self.relay.on_undo = self.undo_from_phone  # Undo on the phone's message about a change merged on its own
        self.watches = Watches(self.charter, find_owner=self.presence.find_owner, runs=self.runs, board=self.board,
                               mail=self.mail, agent=self.agent, relay=self.relay,
                               broadcast=self.broadcast, fake=fake)
        self.agent.watches = self.watches
        self.rounds.watches = self.watches
        self.away.watches = self.watches
        self.away.finds = self.presence
        self.away.relay = self.relay  # whether a paired phone can be reached, for coming back's health (read only)
        self.agent.context_extra = self.context_lines
        self.agent.consult_now = self.engine_line  # a consult of the Mason knows what its tasks run on (eval #25)
        self.greeters += [self.watches.snapshot, self.presence.snapshot]
        # What agents do with their tools while they answer (activity.py): the world sees them at their work.
        self.activity = Activity(self.broadcast)
        self.agent.activity = self.activity
        self.pages.activity = self.activity
        self.greeters.append(self.activity.snapshot)
        # Jobs (DECISIONS 159): one request, one approval, worked until the goal is met, then a plain outcome brought to
        # the owner and kept on the Jobs board. Jobs that were working when the server stopped go on.
        self.jobs = Jobs(self.charter, self.runs, self.agent, self.broadcast, self.broadcast_changes, fake=fake,
                         tasks=self.tasks, lab_tasks=self.lab_tasks, presence=self.presence)
        self.agent.jobs = self.jobs
        self.jobs.questions = self.questions  # a job's question reaches the owner as a question (DECISIONS 256)
        self.desks.jobs = self.jobs  # each desk's screen shows its job's live line
        self.jobs.on_end.append(self.desks.job_changed)
        self.greeters.append(self.jobs.snapshot)
        self.away.jobs = self.jobs  # coming back is grouped by job (away.py, DECISIONS 258)
        if not fake:  # the offline test server never runs Claude Code, so its check is no news
            self.away.engine = self.tasks.engine
        self.jobs.resume()
        # Standing triggers: a new FOIA delivery (or a mail watch's match, a job's end, a time of day) starts the
        # agent's own job without a card, while its grant for that work is at Do and tell me (triggers.py).
        self.triggers = Triggers(self.charter, self.jobs, self.broadcast)
        self.jobs.on_end.append(self.triggers.job_ended)
        self.watches.on_hit.append(self.triggers.mail_hit)
        self.greeters.append(self.triggers.snapshot)
        # A change queued to go in on its own while the owner's checkout had uncommitted work goes in once it is clean:
        # looked at on each job's end and every MERGE_RETRY seconds (automerge.py, lab_merge.py).
        self.jobs.on_end.append(lambda _job: self._spawn(self.retry_merges()))
        self.merge_retry: asyncio.Task | None = None
        # Errands (DECISIONS 166): agents walk to each other along the org file's routes, from records: the Mailman
        # carries a records delivery to the Lab, Genesis walks to a lead whose runs failed twice. Grants nothing. A
        # delivery on its way fires the Lab's standing trigger when the Analyst takes it, not before.
        self.errands = Errands(self.charter, self.broadcast, jobs=self.jobs, agent=self.agent, runs=self.runs,
                               presence=self.presence, on_approvals=self.broadcast_changes, fake=fake,
                               triggers=self.triggers)
        self.triggers.carried = self.errands.carrying
        self.mail.errands = self.errands
        self.rounds.errands = self.errands
        # A job across agents (DECISIONS 169): its steps are carried on foot, and Genesis' round reroutes a declined one.
        self.jobs.errands = self.errands
        # The board (DECISIONS 201): each job is an item, its runs and outcome its log; an entry between agents who
        # live apart is walked over (a rendering of the entry); stopping an item stops its job.
        self.jobs.board = self.board
        self.board.jobs = self.jobs
        self.questions.board = self.board  # a job's question is answered on the job's item, as the owner's entry
        self.board.on_entry.append(self.errands.from_entry)
        self.board.on_state.append(self.board_state)
        # A done is a claim: mechanical checks, then a fresh-context grader's verdict; Genesis' supervision decisions
        # run on hard signals in code; a cheap watcher may flag drift as one more signal (board_checks.py).
        self.verifier = Verifier(self.board, self.agent, fake=fake, jobs=self.jobs)  # a conversation's done
        self.jobs.grader = JobGrader(self.agent, fake=fake)  # a job's one judge, in its own loop (DECISIONS 229)
        self.supervisor = Supervisor(self.board, self.agent, fake=fake, jobs=self.jobs)
        self.supervisor.on_decision.append(self.supervision_told)  # a stop or an extension reaches the owner
        self.drift = DriftWatcher(self.board, self.agent, fake=fake)
        self.rounds.jobs = self.jobs
        self.publisher.agent_jobs = self.jobs  # a publish request waits for the Mason's jobs to settle (DECISIONS 259)
        # A card whose subject ended goes, saying why: "more room" for an item that ended, a change that no longer
        # merges (stale_cards.py; only the kinds the charter's WITHDRAWABLE list allows).
        self.stale_cards = StaleCards(self.charter, self.board, repo=self.tasks.repo, runs=self.runs)
        self.stale_cards.on_withdrawn.append(self.broadcast_changes)
        self.runs.watch(self.stale_cards.observe)
        self.greeters.append(self.errands.snapshot)
        # The owner's council (DECISIONS 189): figures debating the owner's question one at a time to a synthesis. A
        # session starts only from the owner (the Council page, or their own words to Genesis, council_by_words); its
        # outcome reaches the phone while they are away, and "Do it" sends one action to Genesis as their request.
        self.council = Council(self.charter, self.agent, self.broadcast, fake=fake, web=self.web_tools.web)
        self.agent.council = self.council  # council_convene: Genesis convenes it from the owner's own words (196)
        council_line = CouncilLine(self.relay, self.council, self.council_do_from_phone)
        self.relay.add_part(council_line)
        # Genesis' reach (DECISIONS 197): records read back or sent to the phone word for word, pictures of the world,
        # stopping and extending work, cards instead of refusals after reading, and timed checks on jobs and the council.
        self.reach = Reach(self.charter, relay=self.relay, council=self.council, council_line=council_line,
                           jobs=self.jobs,
                           eyes=getattr(self.tasks, "eyes", None), repo=getattr(self.tasks, "repo", None),
                           broadcast=self.broadcast, fake=fake)
        self.reach.perform = getattr(self.agent, "perform", None)
        self.reach.worlds = lambda: len(self.clients)
        self.agent.reach = self.reach
        self.watches.jobs, self.watches.council, self.watches.timed = self.jobs, self.council, self.reach.timed
        self.jobs.on_end.append(lambda job: self.watches.event(  # a job brings its own outcome (jobs.deliver)
            "job", job["id"], job["state"], title=job.get("title", ""),
            detail="" if job.get("private") else str((job.get("outcome") or {}).get("found", "")),
            brought=not job.get("parent")))
        self.council.on_outcome.append(lambda record: self.watches.event(
            "council", record["id"], "ended", title=record.get("question", ""),
            detail="Its outcome is on the Council page; text Genesis “send me the thesis” for it on your phone."))
        # Charts (DECISIONS 203): make_chart's records, each value checked against the record it names with the maker's
        # own grants, drawn by fixed server code; the world asks for one ({"type": "chart"}), its screens read the pages.
        self.charts = Charts(self.charter, web=self.web_tools, desks=self.desks, board=self.board, jobs=self.jobs,
                             fake=fake, broadcast=self.broadcast)
        self.agent.charts = self.charts
        # In the work agents do (DECISIONS 206): a look, the Lab's outcome, a woken board turn.
        self.jobs.charts = self.charts
        self.pages.charts = self.charts
        self.reach.charts = self.charts
        self.greeters.append(self.charts.snapshot)
        self.voice.speakers = self.council.voices  # members read aloud in their own voices
        self.voice.extra_names = self.council.spoken_names  # "Nietzsche, …" reaches Genesis while a council sits
        self.voice.room_listener = self.council.hears_in  # words to nobody in the council hall: Genesis (DECISIONS 196)
        self.greeters.append(self.council.snapshot)
        # The Workshop's terminal (terminal.py, DECISIONS 274): the owner's own terminal window, laid over
        # the building's glass by Hyprland. The world may only ask to show it there or hide it; its keys never pass
        # through the game. Its sessions' states (`claude agents --json`) go to the glass.
        self.terminal = Terminal(self.broadcast, worlds=lambda: len(self.clients), fake=fake)
        self.greeters.append(self.terminal.snapshot)

    def _spawn(self, work) -> None:
        try:
            asyncio.get_running_loop().create_task(work)
        except RuntimeError:  # no loop (a synchronous test)
            work.close()

    async def retry_merges(self) -> None:
        for merger in (self.tasks.automerge, *(runner.automerge for runner in self.lab_tasks.all())):
            try:
                await merger.retry_blocked()
            except Exception:
                log.exception("applying a change that waited for a clean checkout failed")

    def start_merge_retry(self) -> None:
        async def forever() -> None:
            while True:
                await asyncio.sleep(MERGE_RETRY)
                await self.retry_merges()
        if self.merge_retry is None:
            self.merge_retry = asyncio.get_running_loop().create_task(forever())

    def context_lines(self, contractor) -> list[str]:
        """What changes between turns besides the usual: Genesis' rounds, the agent's watches, what it brought you."""
        lines = list(self.rounds.context_lines(contractor))
        lines += self.watches.context_lines(contractor)
        lines += self.presence.context_lines(contractor)
        lines += self.presence.phone_line(contractor)  # so nobody promises a text with no phone paired
        lines += self.jobs.context_lines(contractor)  # its jobs and their outcomes; Genesis also everyone's (jobs.py)
        lines += self.triggers.context_lines(contractor)  # its standing triggers and whether each can fire
        lines += self.errands.context_lines(contractor)  # who walked to whom and what came of it (errands.py)
        lines += board_lines(self.board, contractor)  # its board items: ids and states, never an entry's words
        lines.append(self.council.context_line(contractor))  # Genesis: the council now, its research, its last thesis
        lines.append(self.brief_line(contractor))  # Genesis: the phone's morning brief, as set (DECISIONS 202)
        lines.append(self.engine_line(contractor))  # the Mason: what its tasks run on now (eval #25)
        return [line for line in lines if line]

    def engine_line(self, contractor) -> str:
        """For the Mason: which engine its tasks run on now and what that costs, and today's runs, from the engine's own
        state, so \"can you run on my subscription?\" gets a true answer (it once said it couldn't tell, and Genesis
        passed the doubt on)."""
        if contractor.id != BUILDER:
            return ""
        engine = self.tasks.engine.snapshot()
        cap = engine["caps"].get("builder_runs", -1)
        return (f"How your tasks run now (the owner switches it in About → Mason): {engine['note']} Today's runs: "
                f"{engine['runs_by_agent'].get(BUILDER, 0)}" + (f" of {cap}." if cap >= 0 else ", no daily limit."))

    def brief_line(self, contractor) -> str:
        """For Genesis: whether the phone's morning brief (brief.py) is on and when, what it covers and where the owner
        sets it, so "text me every morning" gets a true answer (eval S3). From the relay's settings; Genesis can't
        change them."""
        if contractor.id != RIGHT_HAND:
            return ""
        from .brief import settings_of
        setting = settings_of(self.relay.settings.get("brief"))
        when = f"on, daily at {setting['at']} local time" if setting["on"] else "off"
        return (f"The phone's morning brief: {when}. The Hyprtown server texts it from the records (no model): requests "
                "waiting for the owner, questions for them, tasks that started, finished or stopped, today's important "
                "mail (senders and subjects) and what was spent. Only the owner turns it on or off or sets its time "
                "(the world's Phone page, Morning brief); you can't, so for a daily text point them there.")

    def supervision_told(self, record: dict) -> None:
        """Genesis' supervision (board_checks.Supervisor) stopped or extended work: the owner hears it from Genesis, as
        DECISIONS 198 promised ("Genesis extends, redirects or stops and tells the owner after"). A stop comes to them
        (a walk-over, or the phone while away); an extension goes in the since-you-left digest. A steer stays on the
        board and in Genesis' own context. Words from the record and the decision's own line for the owner."""
        action = record.get("action")
        if action not in ("stop", "extend") or record.get("refused"):
            return
        title = str(record.get("title") or record.get("item") or "a task")[:80]
        line = (f"I stopped “{title}”" if action == "stop" else f"I gave “{title}” more room") + \
            (f": {record['tell_owner']}" if record.get("tell_owner") else ".")
        card = {"kind": "job", "id": record["job"]} if record.get("job") else None
        try:
            self.presence.find_owner(RIGHT_HAND, line, card, urgency="normal" if action == "stop" else "news",
                                     source="supervision", ref=str(record.get("item", "")))
        except Exception:
            log.exception("telling the owner about a supervision decision failed")

    def board_state(self, item: dict) -> None:
        """An item stopped on the board (its supervisor, the owner, or its envelope's card refused) stops its job."""
        job = self.jobs.get(str(item.get("job_id") or "")) if item.get("job_id") else None
        if item.get("state") == "stopped" and job is not None and job.get("state") in ("proposed", "running",
                                                                                         "waiting", "paused"):
            self._spawn(self.jobs.stop(job["id"], by="its board item"))

    async def found(self, record: dict) -> None:
        """A find was delivered in the world: the agent's chat shows it where its conversation stood."""
        await self.broadcast_history(record["agent_id"], busy=record["agent_id"] in self.busy)

    async def round_news(self, payload: dict) -> None:
        """A round's records to every world; when the list changes, Genesis' chat shows the report too."""
        await self.broadcast(payload)
        if payload.get("type") == "rounds" and self.charter.get(RIGHT_HAND) is not None:
            await self.broadcast_history(RIGHT_HAND, busy=RIGHT_HAND in self.busy)

    @staticmethod
    def sec_contact_snapshot() -> dict:
        """The owner's SEC contact email as the reader will send it (webread.sec_contact), for About → SEC EDGAR."""
        return {"type": "sec_contact", "value": webread.sec_contact()}

    def models_snapshot(self) -> dict:
        """Every conversational agent's models (models.py), the seed's first, in the charter's order."""
        return models.snapshot([(c.id, c.name) for c in self.charter.contractors.values()])

    def builder_observe(self, run: dict, event: dict) -> None:
        if run.get("source") == "task" and event.get("type") in ("run.started", "run.finished"):
            asyncio.get_running_loop().create_task(self.broadcast(self.tasks.engine.snapshot()))

    async def refresh_builder(self, force: bool = False) -> None:
        """Look for Claude Code (off the event loop: it runs the CLI twice) and tell the worlds what was found."""
        try:
            await asyncio.to_thread(self.tasks.engine.refresh, force)
        except Exception:  # only ever a stale note in About
            logging.getLogger("agora").exception("checking for Claude Code failed")
        await self.broadcast(self.tasks.engine.snapshot())

    def contractor_name(self, contractor_id: str) -> str:
        contractor = self.charter.contractors.get(contractor_id)
        return contractor.name if contractor is not None else contractor_id.replace("-", " ").title()

    async def http(self, connection: ServerConnection, request: Request) -> Response | None:
        """An agent screen's page (screens.py), a project's preview (previews.py), or None to go on with the WebSocket
        handshake."""
        preview = self.previews.answer(request.headers.get("Host", ""), request.path,
                                       request.headers.get("Range", ""))
        if preview is not None:  # a preview's host name never goes on to the handshake
            headers = Headers({**preview.headers, "Content-Type": preview.content_type,
                               "Content-Length": str(len(preview.body))})
            reason = {200: "OK", 206: "Partial Content", 413: "Too Large", 416: "Range Not Satisfiable",
                      500: "Not Built", 503: "Building"}.get(preview.status, "Not Found")
            return Response(preview.status, reason, headers, preview.body)
        confirm = await self.outside.http(request.path, request.headers.get("Host", ""), connection.local_address[1])
        if confirm is not None:
            status, body = confirm
            data = body.encode()
            headers = Headers({**outside.HEADERS, "Content-Length": str(len(data))})
            return Response(status, {200: "OK", 403: "Forbidden"}.get(status, "Not Found"), headers, data)
        found = self.pages.answer("GET", request.path)
        if found is None:
            return None
        headers = Headers({**SCREEN_HEADERS, "Content-Type": found.content_type, "Content-Length": str(len(found.body))})
        return Response(found.status, "OK" if found.status == 200 else "Not Found", headers, found.body)

    async def handle(self, ws: ServerConnection) -> None:
        try:
            first = json.loads(await asyncio.wait_for(ws.recv(), timeout=5))
        except (asyncio.TimeoutError, ValueError):
            await ws.close(4001, "auth required")
            return
        if first.get("type") != "auth" or not hmac.compare_digest(str(first.get("token", "")), self.token):
            await ws.close(4003, "bad token")
            return
        # A world coming back to an empty server was away; one joining another that is here was not.
        since = self.away.arrived() if not self.clients else None
        self.clients.add(ws)
        self.relay.worlds_changed(len(self.clients))
        self.presence.worlds_changed(len(self.clients))
        try:
            await self.send(ws, {"type": "ready", "live": not self.fake, "demo": self.runs.demo,
                                 # Each agent has its own models now (the `models` report, About → Models).
                                 "model": "offline-test" if self.fake else "a model per agent",
                                 "contractors": sorted(self.charter.contractors),
                                 "commit": self.life.commit["commit"],
                                 "screens": self.pages.base(ws.local_address[1])})
            await self.send(ws, self.life.status())
            await self.send(ws, {"type": "charter", **shown_snapshot(self.charter.snapshot())})
            await self.send(ws, self.approvals_payload())
            await self.send(ws, {"type": "runs", "items": self.runs.recent()})
            if since is not None:
                await self.recheck_claude_code()
            news = self.away.digest(since)
            if news:
                await self.send(ws, news)
            await self.send(ws, self.relay.snapshot())
            await self.send(ws, self.mail.snapshot())
            for greet in self.greeters:
                await self.send(ws, greet())
            async for raw in ws:
                try:
                    message = json.loads(raw)
                except ValueError:
                    await self.send(ws, {"type": "error", "message": "invalid JSON"})
                    continue
                if not isinstance(message, dict):  # valid JSON but not a message ([], "x", null): say so, stay open
                    await self.send(ws, {"type": "error", "message": "a message must be a JSON object"})
                    continue
                try:
                    await self.dispatch(ws, message)
                except ConnectionClosed:
                    raise
                except Exception:  # one bad message never closes the world's connection (and its live view)
                    log.exception("handling a %r message failed", message.get("type"))
                    await self.send(ws, {"type": "error", "message": "The Hyprtown server couldn't handle that; its log "
                                                                     "says why."})
        except ConnectionClosed:
            pass  # The world closed or crashed; replies already in flight still persist.
        finally:
            self.clients.discard(ws)
            if not self.clients:
                self.away.left()
            self.relay.worlds_changed(len(self.clients))
            self.presence.worlds_changed(len(self.clients))
            await self.terminal.left(ws)  # a terminal this world showed goes with it

    async def came_back(self, left: float) -> None:
        """The owner is back at an open world after being away since `left`: what happened meanwhile, to the worlds
        (away.py: only after MIN_AWAY, and only when something did)."""
        await self.recheck_claude_code()
        news = self.away.back(left)
        if news:
            await self.broadcast(news)

    async def recheck_claude_code(self) -> None:
        """Before coming back says Claude Code can't run, look again (off the event loop) if its last check said so: the
        owner may have signed in at a terminal while away."""
        engine = self.away.engine
        if engine is not None and engine.status.get("state") in away_records.CANT_RUN_STATES:
            try:
                await asyncio.to_thread(engine.refresh, True)
            except Exception:
                log.exception("checking for Claude Code failed")

    async def dispatch(self, ws, message: dict) -> None:
        kind = message.get("type")
        if self.life.restarting_now and kind != "restart":
            # Restarting once idle: nothing new may start between the last check and the exit.
            refusal = {"type": "error", "message": f"{lifecycle.RESTARTING}. Try again in a moment."}
            if "request_id" in message:
                refusal["request_id"] = str(message.get("request_id", ""))
            await self.send(ws, refusal)
            return
        if kind == "say":
            # Run concurrently so one contractor's slow turn doesn't block another's history.
            asyncio.create_task(self.say(ws, message))
        elif kind == "voice":
            await self.voice.handle(ws, message)
        elif kind == "open":
            await self.open(ws, message)
        elif kind == "forget":
            await self.forget(ws, message)
        elif kind == "resolve":
            await self.resolve(ws, message)
        elif kind == "answer":
            try:
                await self.questions.answer(str(message.get("question_id", "")), "you",
                                            option=message.get("option"), text=message.get("text"))
            except QuestionError as error:
                await self.send(ws, {"type": "error", "message": str(error)})
        elif kind == "start_sample_run":
            contractor = self.contractor(message)
            try:
                if not contractor:
                    raise ValueError("unknown contractor")
                await self.runs.start_sample(contractor.id, self.charter.benches(contractor),
                                             fail=bool(message.get("fail", False)))
            except ValueError as error:
                await self.send(ws, {"type": "error", "message": str(error)})
        elif kind == "cancel_run":
            await self.runs.cancel(str(message.get("run_id", "")))
        elif kind == "explainer_demo":
            # Illustration only, and only from the offline test server: no contractor has a tool for explainers
            # until the owner grants world.explain (a charter change, DECISIONS 68).
            if not self.fake:
                await self.send(ws, {"type": "error", "message": "Only the offline test server makes demo explainers."})
            else:
                try:
                    await self.send(ws, explainers.demo(str(message.get("kind", "bars"))))
                except explainers.ExplainerError as error:
                    await self.send(ws, {"type": "error", "message": str(error)})
        elif kind == "errand_demo":
            try:
                self.errands.demo()
                await self.errands.tick()
            except (ErrandError, OSError, ValueError) as error:
                await self.send(ws, {"type": "error", "message": str(error)})
        elif kind == "preview":
            try:
                self.tasks.preview(str(message.get("run_id", "")), self.broadcast)
            except PolicyError as error:
                await self.send(ws, {"type": "error", "message": str(error)})
        elif kind == "repo" and message.get("action") in ("publish", "sync") and self.outside.on:
            await self.repo_outside(ws, message)
        elif kind == "repo":
            reply = await self.publisher.handle(message)
            if reply:
                await self.send(ws, reply)
        elif kind == "phone" and message.get("action") == "pair" and self.outside.on:
            await self.pair_outside(ws)
        elif kind in ("presence", "phone"):
            was_away, left = self.relay.away(), self.relay.last_input  # relay.py's reading, before and after: read only
            await self.relay.handle(message)
            if kind == "presence":
                self.presence.update(message)  # where the owner is and whether they're busy (presence.py)
                if was_away and not self.relay.away():
                    await self.came_back(left)
        elif kind == "find":
            await self.presence.handle(message)
        elif kind == "subject_opened":
            # Nobody walks over to say what the owner is looking at: the finds the world knew of (`ids`), or all.
            self.presence.opened(message.get("subject"), message.get("ids"))
        elif kind == "watches":
            reply = await self.watches.handle(message)
            if reply:
                await self.send(ws, reply)
        elif kind == "genesis":
            if message.get("action") == "settings":
                oversight.set_caps(message.get("caps"))
                self.jobs.wake_paused()  # a check held on today's checking budget looks again now (DECISIONS 229)
                await self.broadcast(oversight.snapshot())
            elif message.get("action") == "rounds":
                self.rounds.set_settings(message)
                await self.broadcast(self.rounds.snapshot())
            elif message.get("action") == "round_now":
                asyncio.create_task(self.rounds.round("asked"))
        elif kind == "capture":
            # The game's window, answering a request this server made just now for the owner's picture (reach.py):
            # taken only for that request's id, only as a plain JPEG, and passed only to the paired phone.
            self.reach.captured(message)
        elif kind == "board":
            await self.board.handle(ws, message, self.send)
        elif kind == "chart":
            # A chart the owner's world shows (a chat card, a board entry's ref): the record whole and its picture.
            await self.send(ws, await asyncio.to_thread(self.charts.reply, message))
        elif kind == "council":
            if message.get("action") == "do":
                asyncio.create_task(self.council_do(ws, message))
            else:
                await self.council.handle(ws, message, self.send)
        elif kind == "models":
            if message.get("action") == "settings":
                agent_id = str(message.get("agent_id", ""))
                model = message.get("model")
                try:
                    if agent_id not in self.charter.contractors:
                        raise ValueError("unknown agent")
                    models.set_model(agent_id, str(message.get("purpose", "")),
                                     model if isinstance(model, str) else None)
                except ValueError as error:
                    await self.send(ws, {"type": "error", "message": f"Model not changed: {error}"})
                await self.broadcast(self.models_snapshot())
        elif kind == "builder":
            if message.get("action") == "settings":
                self.tasks.engine.set(message)
                await self.broadcast(self.tasks.engine.snapshot())
            elif message.get("action") == "refresh":
                await self.refresh_builder()
        elif kind == "lab":
            await self.lab.handle(message)
        elif kind == "projects":
            reply = await self.handle_projects(message)
            if reply:
                await self.send(ws, reply)
        elif kind == "jobs":
            reply = await self.jobs.handle(message)
            if reply:
                await self.send(ws, reply)
        elif kind == "triggers":
            reply = await self.triggers.handle(message)
            if reply:
                await self.send(ws, reply)
        elif kind == "sec_contact":
            # The owner's contact email for the SEC (About → SEC EDGAR); webread.save_sec_contact checks it.
            try:
                webread.save_sec_contact(message.get("value"))
            except ValueError as error:
                await self.send(ws, {**self.sec_contact_snapshot(), "notice": str(error)})
            else:
                await self.broadcast(self.sec_contact_snapshot())
        elif kind in ("mail_check", "mail_setup", "mail_propose", "mail_seen", "foia_track"):
            reply = await self.mail.handle(message)
            if reply:
                await self.send(ws, reply)
        elif kind == "permissions":
            await self.permissions(ws, message)
        elif kind == "reports_read":
            if reports.mark_read(message.get("ids")):
                await self.broadcast(reports.snapshot())
        elif kind == "undo_change":
            try:
                run_id = str(message.get("run_id", ""))
                await self.merger_for_run(run_id).undo(run_id)
            except PolicyError as error:  # MergeBlocked too: say why; nothing changed
                await self.send(ws, {"type": "error", "message": str(error)})
                await self.send(ws, reports.snapshot())  # the card's Undo comes back
        elif kind == "terminal":
            # The Workshop's terminal (terminal.py): show over the glass, checked there, or hide.
            await self.send(ws, await self.terminal.handle(ws, message))
        elif kind == "restart":
            if message.get("cancel"):
                if self.life.cancel_restart():
                    await self.broadcast(self.life.status())
            elif not self.life.ask_restart():
                await self.send(ws, self.life.status())  # already on its way: say where it stands
        else:
            await self.send(ws, {"type": "error", "message": f"unknown message type {kind!r}"})

    async def broadcast(self, payload: dict) -> None:
        self.relay.observe(payload)  # a task that stopped is news for the phone while the user is away
        watches = getattr(self, "watches", None)
        if watches is not None:
            watches.observe(payload)  # a record a watch waits for changed (watches.py)
        for ws in list(self.clients):
            await self.send(ws, payload)

    async def close_clients(self, code: int, reason: str) -> None:
        for ws in list(self.clients):
            with contextlib.suppress(Exception):
                await asyncio.wait_for(ws.close(code, reason), 3)

    async def broadcast_changes(self, charter: bool = False) -> None:
        for ws in list(self.clients):
            if charter:
                await self.send(ws, {"type": "charter", **shown_snapshot(self.charter.snapshot())})
            await self.send(ws, self.approvals_payload())
            await self.send(ws, reports.snapshot())  # an approval the charter decided on its own is reported
            await self.send(ws, budgets.snapshot())

    async def permissions(self, ws, message: dict) -> None:
        """The owner's Permissions page (DECISIONS 140). Two steps, so nothing changes without an explicit confirmation:
        "preview" checks the changes and answers this world alone with exactly what would change and a one-time token;
        "confirm" with that token, from the same world within PREVIEW_SECONDS, applies them (Charter.set_permissions, as
        "you": only an authenticated world reaches this, and no contractor's tool does). "cancel" drops a preview."""
        action = message.get("action")
        now_s = time.monotonic()
        self.permission_previews = {token: entry for token, entry in self.permission_previews.items()
                                    if entry[0] in self.clients and now_s - entry[2] < PREVIEW_SECONDS}
        if action == "preview":
            try:
                changes = self.charter.check_permissions(message.get("changes"))
            except ValueError as error:
                await self.send(ws, {"type": "permissions", "state": "refused", "detail": str(error)})
                return
            if not changes:
                await self.send(ws, {"type": "permissions", "state": "unchanged", "detail": "Nothing would change."})
                return
            token = secrets.token_urlsafe(12)
            self.permission_previews[token] = (ws, changes, now_s)
            await self.send(ws, {"type": "permissions", "state": "preview", "token": token, "changes": changes})
        elif action == "confirm":
            token = str(message.get("token", ""))
            entry = self.permission_previews.pop(token, None)
            if entry is None or entry[0] is not ws:
                await self.send(ws, {"type": "permissions", "state": "refused",
                                     "detail": "That confirmation has expired. Review the changes again."})
                return
            if self.outside.on and outside.permission_raises(entry[1]):
                # Giving more is confirmed outside the game (outside.py); the preview stays, so Confirm offers it again.
                self.permission_previews[token] = entry
                how = await self.outside.offer(f"permissions:{token}", "Change what your agents may do?",
                                               permission_lines(self.charter, entry[1]), "Confirm",
                                               lambda via: self.apply_permissions(token, entry[1], via))
                await self.send(ws, {"type": "permissions", "state": "outside",
                                     "detail": f"Confirm this outside the game: {how}"})
                return
            try:
                await self.apply_permissions(token, entry[1], "world")
            except ValueError as error:
                await self.send(ws, {"type": "permissions", "state": "refused", "detail": str(error)})
        elif action == "cancel":
            self.permission_previews.pop(str(message.get("token", "")), None)
        elif action == "history":
            await self.send(ws, {"type": "permissions", "state": "history",
                                 "history": self.charter.permissions_history()})
        else:
            await self.send(ws, {"type": "error", "message": "unknown permissions action"})

    async def apply_permissions(self, token: str, changes: list[dict], via: str) -> str:
        """A confirmed preview, applied as "you" (Charter.set_permissions) and told to every world. `via`: "world", or
        the channel outside the game it was confirmed on. Raises ValueError, in words, when it can't."""
        self.permission_previews.pop(token, None)
        if self.charter.check_permissions(Charter.as_request(changes)) != changes:
            raise ValueError("Something changed since you reviewed this. Review the changes again.")
        applied = self.charter.set_permissions(Charter.as_request(changes), by="you", via=via)
        log.info("permissions changed by you (%s): %s", via, "; ".join(
            f"{c['contractor_id']} {c.get('capability') or c.get('budget')} {c['old']} -> {c['new']}"
            for c in applied))
        self.jobs.wake_paused()  # a job paused on a day's budget looks again now (DECISIONS 216)
        await self.broadcast_changes(charter=True)
        await self.broadcast({"type": "permissions", "state": "saved", "changes": applied,
                              "history": self.charter.permissions_history()})
        return "Saved: " + "; ".join(permission_lines(self.charter, applied))

    # ---- decisions outside the game (outside.py) ----------------------------------------------------------------------

    def approvals_payload(self) -> dict:
        """The approvals for the worlds; a pending one the game may not approve says why, and how to confirm it once
        a confirmation is out (never its code)."""
        snapshot = self.charter.approvals_snapshot()
        if self.outside.on:
            for item in snapshot["items"]:
                if item.get("status") == "pending":
                    why = outside.approval_stakes(self.charter, item)
                    if why:
                        item["confirm_outside"] = why
                        waiting = self.outside.waiting(f"approval:{item['id']}")
                        if waiting:
                            item["outside"] = waiting
                        if self.shortcut is not None and self.shortcut.ready():
                            item["confirm_key"] = self.shortcut.key  # "Press Super+Y to confirm" (DECISIONS 272)
        return {"type": "approvals", **snapshot}

    async def start_shortcut(self, port: int) -> None:
        """The confirm key (outside.Shortcut, DECISIONS 272): on a live server whose confirmations go to the owner's
        desktop, listening at $XDG_RUNTIME_DIR/agent-agora/confirm-<port>.sock. Off with --fake (nothing reaches a
        desktop) and where it can't listen (not Linux, no runtime folder)."""
        if self.fake or not self.outside.on or not isinstance(self.outside.channel, outside.Desktop):
            return
        shortcut = outside.Shortcut(self.outside, self.outside.channel.tell, port=port)
        if await shortcut.start():
            self.shortcut = shortcut
        else:
            self.outside.shortcut = None

    async def stop_shortcut(self) -> None:
        if self.shortcut is not None:
            await self.shortcut.stop()
            self.shortcut = None
            self.outside.shortcut = None

    def where_decided(self, approval: dict) -> str:
        """Where the owner can decide a waiting request, for Genesis (roster.where_words): the world, a desktop
        confirmation (and whether one is open now), the phone's buttons (and whether it went). Read, never decided."""
        from .roster import where_words
        stakes = outside.approval_stakes(self.charter, approval) if self.outside.on else ""
        confirm = self.outside.waiting(f"approval:{approval.get('id')}") if stakes else None
        key = self.shortcut.key if self.shortcut is not None and self.shortcut.ready() else ""
        return where_words(stakes, confirm, paired=self.relay.chat is not None,
                           phone_decides=self.relay.decidable(approval),
                           sent=self.relay.records.get(str(approval.get("id", ""))), key=key)

    async def outside_changed(self) -> None:
        for ws in list(self.clients):
            await self.send(ws, self.approvals_payload())
        await self.relay.broadcast()

    async def approve_outside(self, ws, approval: dict, why: str, option: str = "") -> None:
        """The world pressed Approve on a high-stakes request: nothing is decided; a confirmation goes outside.
        `option`: the card's second way to approve (Charter.resolve), confirmed as such."""
        approval_id = approval["id"]
        who = self.contractor_name(str(approval.get("requested_by", "")))

        async def act(via: str) -> str:
            current = next((a for a in self.charter.approvals() if a["id"] == approval_id), None)
            if current is None or current.get("status") != "pending":
                return "That was already decided."
            try:
                decided = self.charter.resolve(approval_id, "approve", decided_by=f"you ({via})", option=option)
            except ValueError as error:
                return f"Not done: {error}."
            await self.decided(decided)
            if decided["status"] == "approved":
                return f"Approved: {decided.get('summary', '')}"
            return f"Not yet: {decided.get('error', 'it is still waiting')}" if decided["status"] == "pending" else \
                f"It couldn't go ahead: {decided.get('error', decided['status'])}"

        lines = [f"{who} asks: {approval.get('summary', '')}", f"This waits for you outside the game because {why}."]
        payload = approval.get("payload") if isinstance(approval.get("payload"), dict) else {}
        if option == ALLOW_SITES:  # DECISIONS 222: the press also raises the desk's allowed sites
            lines.append("Approving also allows " + ", ".join(str(s) for s in payload.get("allow_sites") or [])
                         + " (and their subdomains) for this desk from now on.")
        for line in (payload.get("plain") or [])[:6] if approval.get("kind") == projects.ACCESS else []:
            lines.append(str(line)[:400])
        for test in (payload.get("tests_changed") or [])[:4] if isinstance(payload.get("tests_changed"), list) else []:
            lines.append(str(test.get("words") if isinstance(test, dict) else test)[:300])
        verb = "Approve and allow" if option == ALLOW_SITES else "Approve"
        how = await self.outside.offer(f"approval:{approval_id}", f"{verb}: {approval.get('summary', '')}"[:120],
                                       lines, verb, act)
        await self.send(ws, {"type": "error", "message": f"Confirm this outside the game: {how}"})

    async def pair_outside(self, ws) -> None:
        """Pair a phone: the code is shown outside the game, never in it (a phone paired by the game's code could
        decide everything the phone decides)."""
        async def act(_via: str) -> str:
            await self.relay.begin_pairing()
            await self.relay.broadcast()
            return self.relay.pairing_words()

        how = await self.outside.offer("phone:pair", "Pair a phone with your Hyprtown?",
                                       ["Your Hyprtown will show a one-time code here; send it to your bot in Telegram.",
                                        "The paired chat can approve and reject what waits for you."],
                                       "Show the code", act)
        await self.send(ws, {"type": "error", "message": f"Confirm this outside the game: {how}"})

    async def repo_outside(self, ws, message: dict) -> None:
        """The owner's own Publish or Sync click: pushing to GitHub (or merging its commits in) is confirmed outside."""
        action = str(message.get("action"))
        request = {"type": "repo", "action": action, "sha": message.get("sha"), "remote_sha": message.get("remote_sha")}

        async def act(_via: str) -> str:
            reply = await self.publisher.handle(request)
            if reply:
                await self.broadcast(reply)
                return f"Not done: {reply.get('notice', '')}"
            return "Publishing to GitHub now." if action == "publish" else "Merging GitHub's changes now."

        sha = str(message.get("sha") or "")[:8]
        title = "Publish to GitHub?" if action == "publish" else "Merge GitHub's changes?"
        lines = ([f"Push commit {sha} of your Hyprtown's main to GitHub."] if action == "publish" else
                 [f"Merge GitHub's commit {str(message.get('remote_sha') or '')[:8]} into your main at {sha}."])
        how = await self.outside.offer(f"repo:{action}", title, lines, "Publish" if action == "publish" else "Merge", act)
        # The GitHub card shows a notice with the repository's state (publish.py), as it does for a refusal.
        await self.send(ws, {**self.publisher.snapshot(), "notice": f"Confirm this outside the game: {how}"})

    def contractor(self, message: dict):
        return self.charter.get(str(message.get("contractor_id", "")))

    async def open(self, ws, message: dict) -> None:
        contractor = self.contractor(message)
        if not contractor:
            await self.send(ws, {"type": "error", "message": "that contractor is not conversational yet"})
            return
        store = ContractorStore(contractor.id)
        await self.send(ws, {"type": "history", "contractor_id": contractor.id,
                             "messages": self.shown_history(contractor.id, store),
                             "notes": store.notes(), "busy": contractor.id in self.busy,
                             "chat_spend_today": spend.today(contractor.id),
                             "reports": reports.recent(5, contractor.id)})

    async def forget(self, ws, message: dict) -> None:
        contractor = self.contractor(message)
        number = message.get("number")
        if not contractor or not isinstance(number, int):
            await self.send(ws, {"type": "error", "message": "invalid forget request"})
            return
        store = ContractorStore(contractor.id)
        store.forget(number - 1)
        await self.send(ws, {"type": "memory", "contractor_id": contractor.id, "notes": store.notes()})

    async def resolve(self, ws, message: dict) -> None:
        approval_id, decision = str(message.get("approval_id", "")), str(message.get("decision", ""))
        option = str(message.get("option") or "")[:40]  # the card's second way to approve, if it has one (222)
        if decision == "approve" and self.outside.on:
            # A high-stakes request is never approved over the world's connection (outside.py): Reject still is.
            approval = next((a for a in self.charter.approvals() if a.get("id") == approval_id), None)
            why = outside.approval_stakes(self.charter, approval, option) \
                if approval and approval["status"] == "pending" else ""
            if why:
                await self.approve_outside(ws, approval, why, option)
                return
        try:
            approval = self.charter.resolve(approval_id, decision, option=option)
        except (KeyError, ValueError):
            await self.send(ws, {"type": "error", "message": "unknown approval or decision"})
            return
        await self.decided(approval)

    async def decided(self, approval: dict) -> None:
        """A decision was recorded, in a world or from the phone: every world hears of it."""
        if approval.get("status") != "pending":
            self.outside.drop(f"approval:{approval['id']}")  # decided elsewhere: its confirmation stops working
        log.info("approval %s %s: %s", approval["id"], approval["status"], approval["summary"])
        await self.broadcast_changes(charter=approval["status"] == "approved")

    async def say(self, ws, message: dict) -> None:
        request_id = str(message.get("request_id", ""))
        contractor = self.contractor(message)
        text = message.get("text")
        if not contractor or not isinstance(text, str) or not text.strip():
            await self.send(ws, {"type": "error", "request_id": request_id, "message": "invalid say request"})
            return

        spoke = message.get("voice") is True
        reply: list[str] = []

        async def emit(event: dict) -> None:
            if event["type"] == "delta":
                reply.append(str(event.get("text", "")))
            elif event["type"] == "tool":
                reply.append("\n\n")  # a tool's result splits the reply; the result itself is never spoken
            await self.send(ws, {**event, "request_id": request_id, "contractor_id": contractor.id})

        stop_reason = await self.converse(contractor, text.strip(), emit, channel="voice" if spoke else "world")
        if spoke and message.get("speak") is True and stop_reason not in (None, "refusal"):
            await self.voice.speak(ws, contractor.id, request_id, "".join(reply), Voice.engine(message))

    async def converse(self, contractor, text: str, emit, channel: str = "world",
                       after_reading: bool = False) -> str | None:
        """One conversation turn, from the world or the phone: the busy guard (one turn per contractor at a time,
        wherever it comes from), the turn, every error as a plain message. Returns the stop reason, or None if it
        did not run or failed (emit said why). `after_reading`: the words carry other people's words (a council
        outcome's action whose members read the web): the turn starts as after reading (agent.turn), and the words are
        never taken as an Undo or a council direction."""
        if contractor.id in self.busy:
            await emit({"type": "error", "message": f"{contractor.name} is still answering"})
            return None
        if not after_reading:
            undone = await self.undo_by_words(contractor, text, emit)
            if undone:
                return undone
            council = await self.council_by_words(contractor, text, emit, channel)
            if council:
                return council
        reached = self.charter.budget_check(contractor.id)
        if reached:  # its daily budget (DECISIONS 140): no model call today, said plainly
            await emit({"type": "error", "message": reached})
            return None
        self.busy.add(contractor.id)
        await emit({"type": "status", "state": "running"})

        async def inner(event: dict) -> None:
            if event["type"] == "approvals_changed":
                # An approval that auto-resolved may have created a contractor.
                await self.broadcast_changes(charter=True)
                return
            await emit(event)

        try:
            stop_reason = await self.agent.turn(contractor, ContractorStore(contractor.id), text, inner,
                                                channel=channel, **({"after_reading": True} if after_reading else {}))
            await emit({"type": "done", "stop_reason": stop_reason, "chat_spend_today": spend.today(contractor.id)})
            await self.broadcast(budgets.snapshot())
            return stop_reason
        except credentials.NoApiKey as error:
            await emit({"type": "error", "message": str(error)})
        except anthropic.AuthenticationError:
            await emit({"type": "error", "message": "The Anthropic API didn't accept the API key. Put a valid one in the "
                        "Keychain (About shows how) and restart the Hyprtown server."})
        except anthropic.RateLimitError:
            await emit({"type": "error", "message": "Rate limited by the API. Try again shortly."})
        except anthropic.APIStatusError as error:
            await emit({"type": "error", "message": api_error_text(error)})
        except anthropic.APIConnectionError:
            await emit({"type": "error", "message": "Could not reach the Anthropic API."})
        except Exception as error:  # Surface everything; a silent failure looks like a stuck NPC.
            log.exception("turn failed")
            await emit({"type": "error", "message": f"Sidecar error: {error}"})
        finally:
            self.busy.discard(contractor.id)
            await self.activity.turn_over(contractor.id)  # however the turn ended, its tools are done
        return None

    def desk_added(self, project_id: str) -> None:
        """A project.add the owner approved: its desk's runner, and the world told (projects.py, DECISIONS 176)."""
        self.lab_tasks.refresh()
        self._spawn(self.desks.broadcast())

    def project_started(self, project_id: str, job: dict) -> None:
        """A project.new the owner approved: its folder and desk are made; the desk is told to the world and its agent
        starts its first job (the card showed it), under its own level for the project (Jobs.propose)."""
        self.desk_added(project_id)
        self._spawn(self.first_job(project_id, job))

    async def first_job(self, project_id: str, job: dict) -> None:
        await asyncio.sleep(0)  # after the approval that made the desk is saved and told
        desk = projects.entry(project_id)
        agent = self.charter.get(desk["agent"]["id"]) if desk else None
        if agent is None:
            return
        try:
            approval = self.jobs.propose(agent, job)
        except (JobError, ProposalError) as error:
            log.warning("the new desk %s couldn't start its first job: %s", project_id, error)
            reports.post(agent.id, "", f"{agent.name} couldn't start its first job on {desk['name']}: {error}")
            await self.broadcast(reports.snapshot())
            return
        log.info("the new desk %s started its first job (%s)", project_id, approval["status"])
        await self.broadcast_changes()

    async def handle_projects(self, message: dict) -> dict | None:
        """The world's {"type": "projects"}: "list" (the desks), or "draft" with a rubric file ({"file":
        "docs/projects/<id>.md"}): the owner's own request to add it, filed as Genesis' project.add card, which waits
        for their approval like any other (the dry run's result is on it)."""
        action = message.get("action")
        if action == "draft":
            genesis = self.charter.get("genesis")
            if genesis is None:
                return {"type": "error", "message": "Genesis isn't in the charter, so there's no one to file the card."}
            try:
                path = projects.rubric_path(message.get("file"))
                draft = projects.draft_from_rubric(path.read_text(encoding="utf-8"), path.stem)
                approval = await self.project_adds.propose(genesis, draft, asked_by="you")
            except (projects.EntryError, OSError) as error:
                return {"type": "error", "message": f"Not added: {error}"}
            return {"type": "projects", "filed": approval["id"], **projects.snapshot()}
        return projects.snapshot()

    def merger_for_run(self, run_id: str):
        """Whose Undo a run's change takes: the Lab's (lab_merge.py, the data project) or Builder's (automerge.py)."""
        run = self.runs.snapshots.get(run_id) or {}
        return self.lab_tasks.for_run(run).automerge if run.get("source") == LAB_SOURCE else self.tasks.automerge

    async def undo_from_phone(self, run_id: str) -> str:
        """Undo pressed on the phone (relay.py checked the chat, the message and its one-time nonce): the same undo the
        world's button runs. Returns what happened, in fixed words; raises PolicyError with why it couldn't."""
        merge = await self.merger_for_run(run_id).undo(run_id, by="phone")
        await self.broadcast(reports.snapshot())
        sha = str((merge.get("undo") or {}).get("sha", ""))[:8]
        return f"Undone from your phone: commit {sha} puts the change's files back as they were."

    async def undo_by_words(self, contractor, text: str, emit) -> str | None:
        """"Builder, undo that": the owner's own words take the contractor's newest change merged on its own back out
        (automerge.py), with no model call; the reply is fixed words from the record, kept in the chat's transcript.
        Returns the stop reason when it handled the words, else None (the turn goes on as usual)."""
        if contractor.id in self.busy:
            return None
        self.busy.add(contractor.id)
        try:
            desk = self.lab_tasks.for_agent(contractor.id)  # the Lab's or another desk's (projects.py)
            merger = desk.automerge if desk is not None else self.tasks.automerge
            words = await merger.by_words(contractor, text)
            if words is None:
                return None
            await emit({"type": "status", "state": "running"})
            await emit({"type": "delta", "text": words})
            ContractorStore(contractor.id).append_messages([
                {"role": "user", "content": text}, {"role": "assistant", "content": [{"type": "text", "text": words}]}])
            await emit({"type": "done", "stop_reason": "end_turn", "chat_spend_today": spend.today(contractor.id)})
            return "end_turn"
        finally:
            self.busy.discard(contractor.id)

    async def council_by_words(self, contractor, text: str, emit, channel: str) -> str | None:
        """The owner's words to Genesis that are for the council (council.Council.by_words: convening it, words for a
        sitting council, dismissing it), handled with no model call; the reply is fixed words, kept in Genesis' chat.
        Returns the stop reason when it handled the words, else None (the turn goes on as usual)."""
        if contractor.id != RIGHT_HAND or contractor.id in self.busy:
            return None
        via = {"voice": "voice", "phone": "phone"}.get(channel, "world")
        self.busy.add(contractor.id)
        try:
            words = await self.council.by_words(contractor, text, via)
            if words is None:
                return None
            await emit({"type": "status", "state": "running"})
            await emit({"type": "delta", "text": words})
            ContractorStore(contractor.id).append_messages([
                {"role": "user", "content": text}, {"role": "assistant", "content": [{"type": "text", "text": words}]}])
            await emit({"type": "done", "stop_reason": "end_turn", "chat_spend_today": spend.today(contractor.id)})
            await self.broadcast(self.council.snapshot())
            return "end_turn"
        finally:
            self.busy.discard(contractor.id)

    async def council_do(self, ws, message: dict) -> None:
        """"Do it" on one of the council's next actions, in the world: that one line goes to Genesis as the owner's own
        request (a normal Genesis turn, where the charter decides what it may start), and is marked asked; done only
        when the turn filed something (filed_work, DECISIONS 220)."""
        session_id, n = str(message.get("id", "")), message.get("n")
        genesis = self.charter.get(RIGHT_HAND)
        try:
            record, action = self.council.action(session_id, n)
            if genesis is None:
                raise CouncilError("Genesis isn't in Hyprtown's charter.")
            if genesis.id in self.busy:
                raise CouncilError("Genesis is still answering; press Do it again in a moment.")
        except CouncilError as error:
            await self.send(ws, {"type": "council_note", "error": True, "text": str(error)})
            return
        words = self.council.request_words(record, action)
        self.council.mark_asked(session_id, int(n), "world")
        await self.broadcast(self.council.snapshot())
        await self.send(ws, {"type": "council_note", "error": False,
                             "text": "Sent to Genesis as your request; its answer is in its chat."})
        await self.broadcast_history(genesis.id, busy=True)
        filed: list[bool] = []

        async def emit(event: dict) -> None:
            if filed_work(event):
                filed.append(True)
            if event["type"] == "error":
                await self.send(ws, {"type": "council_note", "error": True, "text": str(event.get("message", ""))})
            elif event["type"] == "memory":
                await self.broadcast({"type": "memory", "contractor_id": genesis.id, "notes": event.get("notes", [])})

        try:
            # A session whose members read the web carries other people's words: Genesis' turn is after reading, so
            # anything it files from this line waits for the owner's own OK (DECISIONS 192).
            await self.converse(genesis, words, emit, channel="world",
                                after_reading=self.council.after_reading(record))
        finally:
            self.council.answered(session_id, int(n), bool(filed))
            await self.broadcast(self.council.snapshot())
            await self.broadcast_history(genesis.id, busy=genesis.id in self.busy)

    async def council_do_from_phone(self, session_id: str, n: int) -> str:
        """"Do n" pressed on the council's message (council.CouncilLine, after the relay's and its own checks): that
        action goes to Genesis as the owner's text, answered on the phone like any text (phone_chat.Texting); after
        reading, as in the world, when the session's members read the web (AfterReading)."""
        try:
            record, action = self.council.action(session_id, n)
        except CouncilError as error:
            return str(error)
        if self.texting.waiting >= PHONE_QUEUE:
            return "I'm still working through your earlier messages; press it again in a minute."
        self.council.mark_asked(session_id, n, "phone")
        self.relay.phone_text_at = self.relay.clock()
        self.relay.phone_active_until = self.relay.clock() + ACTIVE_SECONDS
        words = self.council.request_words(record, action)
        # Carries which action it was, so it is marked done only once Genesis' turn files something (converse_from_phone).
        carrier = DoItAfterReading if self.council.after_reading(record) else DoIt
        self.texting.queue.put_nowait(carrier(words, session_id, n))
        await self.broadcast(self.council.snapshot())
        return "Sent to Genesis as your request."

    async def converse_from_phone(self, text: str) -> str:
        """The user texted Genesis (phone_chat.Texting's worker, never Telegram's poll loop): one Genesis turn on the
        shared transcript, checked against the daily phone-chat cap first and recorded in it after. Every world sees
        Genesis busy, then the turn in its chat. Returns the reply as plain text, or a fixed sentence saying why
        there is none."""
        genesis = self.charter.get(RIGHT_HAND)
        if genesis is None:
            return "Genesis isn't in Hyprtown's charter."
        if self.life.restarting_now:
            return "Hyprtown is restarting; send that again in a minute."
        if not oversight.allowed("phone_chat"):
            return cap_text()
        await self.broadcast_history(genesis.id, busy=True)
        reply: list[str] = []
        failure: list[str] = []
        ran: list[bool] = []
        filed: list[bool] = []

        async def emit(event: dict) -> None:
            if filed_work(event):
                filed.append(True)
            if event["type"] == "status":
                ran.append(True)  # the turn started (not turned away because Genesis was answering in the world)
            elif event["type"] == "delta":
                reply.append(event.get("text", ""))
            elif event["type"] == "error":
                failure.append(str(event.get("message", "")))
            elif event["type"] == "memory":
                await self.broadcast({"type": "memory", "contractor_id": genesis.id, "notes": event.get("notes", [])})

        before = spend.today(genesis.id)
        try:
            await self.converse(genesis, text, emit, channel="phone", after_reading=isinstance(text, AfterReading))
        finally:
            if isinstance(text, DoIt):  # a council "Do n": done only if this turn filed something
                self.council.answered(text.session_id, text.n, bool(filed))
                await self.broadcast(self.council.snapshot())
            if ran:
                after = spend.today(genesis.id)
                # Across midnight the turn's cost is all in the new day's total.
                usd = after["usd"] - (before["usd"] if before["date"] == after["date"] else 0.0)
                oversight.record("phone_chat", max(0.0, usd),
                                 model="offline-test" if self.fake else models.for_agent(genesis.id, "chat"),
                                 ref="phone")
                await self.broadcast(oversight.snapshot())
            # A world turn that started meanwhile is still running: say so, never "not busy".
            await self.broadcast_history(genesis.id, busy=genesis.id in self.busy)
        if failure:
            # The fixed sentences of converse() cross Telegram; an unexpected error's own text stays in the log.
            return ("Something went wrong while I answered that; the Hyprtown server's log says what."
                    if failure[0].startswith("Sidecar error") else failure[0])
        return "".join(reply).strip() or "(no reply)"

    async def broadcast_history(self, contractor_id: str, busy: bool) -> None:
        store = ContractorStore(contractor_id)
        await self.broadcast({"type": "history", "contractor_id": contractor_id,
                              "messages": self.shown_history(contractor_id, store), "notes": store.notes(),
                              "busy": busy, "chat_spend_today": spend.today(contractor_id)})

    def shown_history(self, contractor_id: str, store: ContractorStore) -> list[dict]:
        """The chat as the panel shows it; Genesis' with its rounds' reports where its conversation stood then."""
        rounds = getattr(self, "rounds", None)
        inserts = rounds.chat_events() if rounds is not None and contractor_id == RIGHT_HAND else []
        presence = getattr(self, "presence", None)
        if presence is not None:
            inserts = inserts + presence.chat_events(contractor_id)  # what it brought you (presence.py)
        return display_history(store.load_messages(), events=True, inserts=inserts or None)

    @staticmethod
    async def send(ws, payload: dict) -> None:
        try:
            # Nothing the world is sent may carry the key, whatever an error message happened to quote.
            await ws.send(credentials.redact(json.dumps(payload, ensure_ascii=False), shaped=False))
        except Exception:
            pass  # Client went away; the turn still completes and is persisted.


# The tools whose success means a turn filed work for someone (a job, a task request, a board item, a
# card): a council "Do it" counts as done only after one of them (DECISIONS 220). Asking, reading and watching don't.
FILES_WORK = frozenset((*FILES_AFTER_READING, "start_job", "dispatch", "post", "assign", "start_project", "add_project"))


def filed_work(event: dict) -> bool:
    """Whether a turn's event is a filing tool that went through (not refused, not an error)."""
    return (event.get("type") == "tool" and event.get("tool") in FILES_WORK and not event.get("error")
            and not str(event.get("text", "")).startswith("Not done"))


class PortBusy(OSError):
    """Another server already answers on the port."""


# A server the world starts in place of one that just stopped to restart may come up while that one is still letting
# go of the port: it waits this long for it (one started any other way finds out at once).
PORT_WAIT = 8.0
# How long a Permissions page preview may be confirmed (Sidecar.permissions).
PREVIEW_SECONDS = 300.0
LEVEL_WORDS = {"deny": "Off", "watch": "Watch", "suggest": "Suggest", "ask": "Do with my OK", "tell": "Do and tell me"}


def permission_lines(charter: Charter, changes: list[dict]) -> list[str]:
    """A permissions change in plain words, one line each (the confirmation outside the game shows them)."""
    def shown(value) -> str:
        return "no limit" if value is None else str(value)

    lines = []
    for change in changes[:12]:
        contractor = charter.get(change["contractor_id"])
        name = contractor.name if contractor else change["contractor_id"]
        if "capability" in change:
            lines.append(f"{name}: “{change.get('label') or change['capability']}” from "
                         f"{LEVEL_WORDS.get(change['old'], change['old'])} to {LEVEL_WORDS.get(change['new'], change['new'])}")
        else:
            lines.append(f"{name}: {change['budget'].replace('_', ' ')} from {shown(change['old'])} to "
                         f"{shown(change['new'])}")
    if len(changes) > 12:
        lines.append(f"… and {len(changes) - 12} more.")
    return lines


def claim(host: str, port: int) -> socket.socket:
    """Take the port first. A second server started by mistake must fail before touching anything shared:
    recovery would mark the running server's live tasks as interrupted, and a new token would lock the
    world out of it."""
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)  # a restart may bind again at once
    try:
        sock.bind((host, port))
        sock.listen(64)
    except OSError as error:
        sock.close()
        if error.errno == errno.EADDRINUSE:
            raise PortBusy(error.errno, f"port {port} is already in use") from error
        raise
    sock.setblocking(False)
    return sock


async def claim_when_free(host: str, port: int, wait: float) -> socket.socket:
    deadline = time.monotonic() + wait
    while True:
        try:
            return claim(host, port)
        except PortBusy:
            if time.monotonic() >= deadline:
                raise
            await asyncio.sleep(0.25)


async def run(host: str, port: int, fake: bool, lookup=None) -> int:
    """Serves until asked to restart; returns the exit code (lifecycle.RESTART_EXIT to be started again)."""
    sock = await claim_when_free(host, port, PORT_WAIT if lifecycle.started_by() == "world" else 0.0)
    # The key leaves the environment before anything else can start a process (credentials.py).
    key = await asyncio.to_thread(credentials.load, fake=fake, lookup=lookup or credentials.keychain_lookup)
    token = secrets.token_urlsafe(32)
    sidecar = Sidecar(token, fake)
    sidecar.port = port  # the confirmation page's address (outside.py)
    sidecar.previews.port = port  # the previews' addresses (previews.py)
    sidecar.terminal.port = port  # the terminal's window, workspace and tmux socket are named for it (terminal.py)
    write_token(token)
    sidecar.mail.start()  # mail is read on its own, world or no world, so important mail reaches Genesis
    sidecar.checkins.start()  # the watch for tasks that seem stuck
    sidecar.rounds.start()  # Genesis' rounds, when something changed or work runs an hour without one
    sidecar.publisher.start()  # merges settling into one publish request; a waiting one that no longer fits goes
    sidecar.stale_cards.start()  # cards whose subject ended, swept now and every few minutes
    sidecar.errands.start()  # errands move by the clock: walking, talking, the receiver's answer (errands.py)
    sidecar.supervisor.start()  # the board's hard signals, every minute (board_checks.py)
    sidecar.drift.start()  # new board entries to the drift watcher in batches
    sidecar.lab.start()  # the Lab's look at the project and the Mailman's drop (nothing until the charter has it)
    sidecar.desks.start()  # every other desk's look at its project (projects.py)
    sidecar.watches.start()  # time watches and watches past their time (watches.py)
    sidecar.presence.start()  # finds still coming when the owner goes away go to the phone (presence.py)
    sidecar.triggers.start()  # standing triggers: new deliveries, a time of day, the queue (triggers.py)
    sidecar.start_merge_retry()  # changes waiting for a clean checkout (automerge.py, lab_merge.py)
    sidecar.terminal.start()  # the Workshop's terminal: Hyprland's events, the sessions (terminal.py)
    sidecar.life.started(port)
    await sidecar.start_shortcut(port)  # the confirm key's socket: the port is ours, so an old socket at its path goes
    try:
        async with serve(sidecar.handle, sock=sock, max_size=2**20, process_request=sidecar.http):
            sidecar.relay.start()
            mode = ("OFFLINE TEST MODEL" if fake
                    else f"models: {models.summary(sorted(sidecar.charter.contractors))}; tasks {MODEL}")
            log.info("Hyprtown server on ws://%s:%d (%s); contractors: %s",
                     host, port, mode, ", ".join(sorted(sidecar.charter.contractors)))
            life = sidecar.life
            commit = life.commit
            log.info("Started %s, from %s at %s%s", {"login-item": "by the login item", "world": "by the world"}.get(
                life.started_by, "by hand"), life.repo, commit["commit"] or "an unknown commit",
                " (with uncommitted changes)" if commit["dirty"] else "")
            log.info("%s", key.detail if key.state != "missing" else
                     f"{key.detail} The world shows how to add one; until then contractors can't answer.")
            pending = sidecar.charter.approvals_snapshot()["pending"]
            if pending:
                log.info("%d approval(s) waiting for you in the world's Approvals inbox", pending)
            await life.stopping.wait()
    finally:
        await sidecar.stop_shortcut()
        await sidecar.terminal.stop()  # a terminal over the glass goes back out of sight, still running
        sidecar.life.stopped()
    return sidecar.life.exit_code


def busy_port_text(port: int) -> str:
    """Who holds the port, from what the running server wrote about itself, if it was one of ours."""
    try:
        record = json.loads((agora_home() / "server.json").read_text(encoding="utf-8"))
        os.kill(int(record["pid"]), 0)
        how = {"login-item": "by the login item", "world": "by the world"}.get(record.get("started_by"), "by hand")
        return (f"Another Hyprtown server is already answering on port {port} (pid {record['pid']}, started {how}), so "
                "this one is not starting.")
    except (OSError, ValueError, KeyError, TypeError):
        return f"Port {port} is already in use (another Hyprtown server, or another program), so this one is not starting."


def main() -> None:
    parser = argparse.ArgumentParser(description="The Hyprtown server: contractors' conversations, the charter, "
                                                 "the Mason's tasks and the mail desk, on localhost.")
    parser.add_argument("--port", type=int, default=int(os.environ.get("AGORA_PORT", 8765)))
    parser.add_argument("--fake", action="store_true", help="offline test model; no API calls (also AGORA_FAKE=1)")
    item = parser.add_mutually_exclusive_group()
    item.add_argument("--install-login-item", action="store_true",
                      help="start the server at login and keep it running (a LaunchAgent on macOS, a "
                           "systemd user service on Linux), starting it now")
    item.add_argument("--uninstall-login-item", action="store_true", help="stop the login item's server and remove it")
    item.add_argument("--status", action="store_true", help="whether the login item is installed and the server runs")
    parser.add_argument("--dry-run", action="store_true",
                        help="with --install-login-item or --uninstall-login-item: show what would change, change nothing")
    item.add_argument("--confirm", action="store_true",
                      help="confirm the one confirmation waiting outside the game, as the confirm key does "
                           "(confirm_key.py; DECISIONS 272)")
    args = parser.parse_args()
    if args.confirm:
        from . import confirm_key
        sys.exit(confirm_key.main([]))
    if args.install_login_item:
        sys.exit(loginitem.install(dry_run=args.dry_run))
    if args.uninstall_login_item:
        sys.exit(loginitem.uninstall(dry_run=args.dry_run))
    if args.status:
        sys.exit(loginitem.status())
    fake = args.fake or os.environ.get("AGORA_FAKE") == "1"
    lifecycle.setup_logging()
    try:
        # Localhost only: this process holds API credentials.
        code = asyncio.run(run("127.0.0.1", args.port, fake))
    except PortBusy:
        # Not a failure to retry: launchd leaves a login item be until it is asked again.
        log.info("%s", busy_port_text(args.port))
        code = 0
    except KeyboardInterrupt:
        log.info("Stopped.")
        code = 0
    except Exception as error:
        log.critical("The Hyprtown server stopped: %s", error, exc_info=True)
        code = 1
    if code == lifecycle.RESTART_EXIT:
        log.info("Stopped to restart.")
    sys.exit(code)


if __name__ == "__main__":
    main()
