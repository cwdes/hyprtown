"""Watches ("tell me when…") and agents coming to find the owner (watches.py, presence.py, DECISIONS 150).

Who may watch what (each agent within its own grants), detection by server code from the records' own events (a run
finishing, a request decided, a thread ending, new mail matching a search, a time), the one small
judging call for mail, the line made from the record, who walks over, the phone while the owner is away (relay
templates, never twice), delivery in the world at a pause, the agent's chat and context, Genesis' rounds following up
a stalled watch and skipping a quiet round, Builder's whole run summaries, and the server over the wire.

No network and no model: the offline agent; every test has its own throwaway AGORA_HOME."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace

os.environ.setdefault("AGORA_HOME", tempfile.gettempdir())  # replaced per test, before anything reads it

from agora_sidecar import tasks as task_module
from agora_sidecar.agent import FakeAgent, run_tool_async, tools_for
from agora_sidecar.charter import Charter
from agora_sidecar.presence import FIND, OwnerPresence
from agora_sidecar.store import ContractorStore, display_history
from agora_sidecar.watches import WATCH, WatchError, Watches

AGENTS = ("genesis", "builder", "correspondent", "lab")


def grant(charter, capability, *ids, level="allow"):
    """The owner's charter change (its own pull request), for these tests: the capability exists and these hold it."""
    charter.capabilities[capability] = {"id": capability, "label": capability, "plain": "", "risk": "read",
                                        "always_ask": False, "summary": f"{capability} for the tests.",
                                        "status": "active"}
    for contractor_id in ids:
        contractor = charter.get(contractor_id)
        if contractor is not None:
            contractor.grants[capability] = level


class Relay:
    """relay.py's notify() and away(), recorded."""

    def __init__(self, away=False):
        self.is_away = away
        self.sent = []
        self.told_runs = set()
        self.paired = True

    def away(self):
        return self.is_away

    def status(self):
        return ("paired" if self.paired else "unpaired"), ""

    def notify(self, source, title, body, *, urgent=False, link=None, note=""):
        if not self.is_away:
            return "present"
        self.sent.append({"source": source, "title": title, "body": body, "note": note})
        return "queued"


def run(run_id="run_1", status="running", who="builder", **extra):
    now = datetime.now(timezone.utc).isoformat(timespec="seconds")
    return {"id": run_id, "source": "task", "status": status, "contractor_id": who, "title": "Entrance stairs",
            "started_at": now, "updated_at": now, "detail": "", **extra}


class Runs(SimpleNamespace):
    def active_for(self, contractor_id):
        return next((r for r in self.snapshots.values() if r["contractor_id"] == contractor_id
                     and r["status"] == "running"), None)


class Base(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        self.charter = Charter()
        support.ask_first(self.charter, "builder", "world.change")  # a request to watch waits for the owner
        grant(self.charter, WATCH, *AGENTS)
        grant(self.charter, FIND, *AGENTS)
        self.relay = Relay()
        self.told = []
        self.presence = OwnerPresence(self.charter, self.relay, self.publish)
        self.presence.worlds = 1
        self.runs = Runs(snapshots={"run_1": run()})
        self.agent = FakeAgent(self.charter)
        self.mail = SimpleNamespace(messages={})
        self.watches = Watches(self.charter, find_owner=self.presence.find_owner, runs=self.runs, mail=self.mail,
                               agent=self.agent, relay=self.relay, broadcast=self.publish)
        self.agent.watches = self.watches

    async def publish(self, payload):
        self.told.append(payload)

    def finds(self):
        return self.presence.items


class WhoMayWatch(Base):
    async def test_the_tool_comes_only_with_the_grant_and_reads_only_what_the_agent_may(self):
        builder, mailman, genesis = (self.charter.get(i) for i in ("builder", "correspondent", "genesis"))
        self.assertIn("watch", [t["name"] for t in tools_for(builder, self.charter)])
        # Without owner.watch at Do and tell me: no tool, and the server refuses a call anyway.
        builder.grants[WATCH] = "ask"
        self.assertNotIn("watch", [t["name"] for t in tools_for(builder, self.charter)])
        refused = await run_tool_async(builder, self.charter, ContractorStore("builder"), "watch",
                                       {"what": "run", "id": "run_1", "about": "stairs"}, turn={},
                                       watches=self.watches)
        self.assertTrue(refused.is_error)
        builder.grants[WATCH] = "allow"
        # Builder watches its own run; the Mailman may not watch Builder's; Genesis (agora.status) may.
        self.watches.add("builder", "run", ref="run_1", about="stairs")
        with self.assertRaises(WatchError):
            self.watches.add("correspondent", "run", ref="run_1", about="stairs")
        self.watches.add("genesis", "run", agent="Builder", about="When Builder's stair task is done")
        # Mail only with mail.read: Genesis reads only today's headers, so no mail watches for it.
        with self.assertRaises(WatchError):
            self.watches.add("genesis", "mail", query="FOIA", about="FOIA replies")
        self.watches.add("correspondent", "mail", query="FOIA", about="FOIA replies")
        # A run that already ended can't be watched, and says how it ended.
        self.runs.snapshots["run_2"] = run("run_2", "failed", detail="The walk probe failed at the stair. More.")
        with self.assertRaises(WatchError) as ended:
            self.watches.add("builder", "run", ref="run_2", about="x")
        self.assertIn("walk probe failed", str(ended.exception))
        # The same thing twice is refused; each agent may cancel only its own; the owner may cancel any.
        with self.assertRaises(WatchError):
            self.watches.add("builder", "run", ref="run_1", about="again")
        mine = self.watches.active("builder")[0]
        with self.assertRaises(WatchError):
            self.watches.cancel(mine["id"], "correspondent")
        self.watches.cancel(mine["id"], "you")
        self.assertEqual(self.watches.get(mine["id"])["status"], "cancelled")

    async def test_the_offline_model_sets_a_watch_and_its_context_lists_it(self):
        genesis = self.charter.get("genesis")
        store = ContractorStore("genesis")
        await self.agent.turn(genesis, store, "watch builder", self._emit)
        self.assertEqual(len(self.watches.active("genesis")), 1)
        lines = "\n".join(self.watches.context_lines(genesis))
        self.assertIn("Entrance stairs", lines)
        self.assertIn("come and tell the user", lines)

    async def _emit(self, _event):
        pass


class Firing(Base):
    async def test_a_watch_on_a_jobs_run_waits_for_its_verdict_and_adds_no_second_notice(self):
        # Work model v2: "finished" came before the job's check, and again on every retry; and the job's own end
        # brings its outcome (jobs.deliver), so the watch adds no second walk-over.
        job = {"id": "jb_1", "agent_id": "builder", "title": "Entrance stairs", "state": "running", "runs": []}
        self.watches.jobs = SimpleNamespace(items=[job], get=lambda ref: job if ref == "jb_1" else None)
        early = self.watches.add("genesis", "run", agent="builder", about="set before the run was on its job")
        job["runs"].append({"n": 1, "ref": "run_1"})
        watch = self.watches.add("builder", "run", ref="run_1", about="the stairs")
        self.assertEqual((watch["kind"], watch["ref"]), ("job", "jb_1"))
        self.watches.observe({"type": "run", **run(status="completed", review={"summary": "Steps added."})})
        self.assertEqual([(w["kind"], w["ref"], w["status"]) for w in (self.watches.get(early["id"]), watch)],
                         [("job", "jb_1", "watching")] * 2)
        job["state"] = "done"
        self.assertEqual(self.watches.event("job", "jb_1", "done", title="Entrance stairs", brought=True), 2)
        self.assertEqual(self.watches.get(watch["id"])["status"], "fired")
        self.assertEqual(self.finds(), [])

    async def test_a_run_finishing_brings_genesis_to_the_owner_with_a_line_from_the_record(self):
        watch = self.watches.add("genesis", "run", agent="builder", about="the stair situation")
        finished = run(status="completed", review={"summary": "Steps added."})
        self.watches.observe({"type": "run", **finished})
        self.assertEqual(self.watches.get(watch["id"])["status"], "fired")
        find = self.finds()[-1]
        self.assertEqual((find["agent_id"], find["walker"], find["status"]), ("genesis", "genesis", "coming"))
        self.assertEqual(find["message"], "Mason finished “Entrance stairs”. The change waits for your review.")
        self.assertEqual(find["card"], {"kind": "run", "id": "run_1", "agent": "builder"})
        # A change going in on its own says so, never "waits for your review" (16 Oct).
        self.runs.snapshots["run_2"] = run("run_2")
        self.watches.add("genesis", "run", ref="run_2", about="the jetty")
        self.watches.observe({"type": "run", **run("run_2", "completed", review={"summary": "Warmer."},
                                                    detail="Every check passed, so Mason is applying it on its own: "
                                                           "pictures first, then the merge.")})
        self.assertIn("is applying it on its own", self.finds()[-1]["message"])
        self.assertNotIn("waits for your review", self.finds()[-1]["message"])
        # The world walks Genesis over; once said at a pause, it is delivered and in Genesis' chat where it stood.
        await self.presence.handle({"type": "find", "action": "waiting", "id": find["id"]})
        self.assertEqual(find["status"], "waiting")
        await self.presence.handle({"type": "find", "action": "delivered", "id": find["id"], "how": "in_person",
                                    "ack": "seen"})
        self.assertEqual(find["status"], "delivered")
        shown = display_history([], events=True, inserts=self.presence.chat_events("genesis"))
        self.assertEqual(shown[-1]["tool"], "find")
        self.assertIn("Told you in person", shown[-1]["text"])
        self.assertIn("Mason finished", "\n".join(self.presence.context_lines(self.charter.get("genesis"))))
        self.assertTrue(any(p["type"] == "finds" for p in self.told))

    async def test_other_desks_call_the_module_level_find_owner(self):
        from agora_sidecar import presence
        found = presence.find_owner("lab", "The rows export is ready.", {"kind": "lab", "id": "lab_1"})
        self.assertEqual((found["walker"], found["card"]), ("lab", {"kind": "lab", "id": "lab_1"}))
        # The Mailman's drop speaks in source/text/link.
        found = presence.find_owner(source="correspondent", text="The county sent records.",
                                    link={"view": "mail", "contractor_id": "correspondent", "case_id": "foia_3"})
        self.assertEqual(found["card"], {"kind": "mail", "id": "foia_3"})

    async def test_who_walks_follows_owner_find(self):
        self.charter.get("builder").grants.pop(FIND)
        self.watches.add("builder", "run", ref="run_1", about="stairs")
        self.watches.observe({"type": "run", **run(status="failed", detail="Checks failed: the ramp is too steep.")})
        find = self.finds()[-1]
        self.assertEqual(find["walker"], "genesis")  # Builder may not walk over; Genesis brings it
        self.assertIn("stopped: Checks failed: the ramp is too steep.", find["message"])
        self.charter.get("genesis").grants.pop(FIND)
        self.runs.snapshots["run_3"] = run("run_3")
        self.watches.add("builder", "run", ref="run_3", about="stairs")
        self.watches.observe({"type": "run", **run("run_3", status="cancelled")})
        self.assertEqual(self.finds()[-1]["walker"], "")  # nobody walks: the world says it at a pause

    async def test_away_goes_to_the_phone_by_template_and_never_twice(self):
        self.relay.is_away = True
        self.watches.add("builder", "run", ref="run_1", about="stairs")
        self.watches.observe({"type": "run", **run(status="failed", detail="Ran out of budget. Saved on a branch.")})
        self.assertEqual(self.finds()[-1]["status"], "phoned")
        self.assertEqual(self.relay.sent[-1]["title"], "Failed: Entrance stairs")
        self.assertEqual(self.relay.sent[-1]["source"], "builder")
        # The relay itself already told the phone about this run: no second message.
        self.runs.snapshots["run_4"] = run("run_4")
        self.watches.add("builder", "run", ref="run_4", about="stairs")
        self.relay.told_runs.add("run_4")
        self.watches.observe({"type": "run", **run("run_4", status="failed", detail="x")})
        self.assertEqual(len(self.relay.sent), 1)
        self.assertEqual(self.finds()[-1]["how"], "already")

    async def test_a_find_coming_when_the_owner_leaves_goes_to_the_phone(self):
        self.watches.add("builder", "run", ref="run_1", about="stairs")
        self.watches.observe({"type": "run", **run(status="completed", detail="Finished without changing anything. "
                                                    "The jetty lamps were already warm.")})
        find = self.finds()[-1]
        self.assertEqual(find["status"], "coming")
        self.assertIn("The jetty lamps were already warm.", find["message"])
        clock = [1000.0]
        self.presence.clock = lambda: clock[0]
        self.relay.is_away = True
        await self.presence.tick()
        self.assertEqual(find["status"], "coming")  # a minute's grace
        clock[0] += 61
        await self.presence.tick()
        self.assertEqual(find["status"], "phoned")

    async def test_delivered_only_when_the_owner_got_it_else_missed_and_tried_once_more(self):
        # 2026-10-09: the Mailman said his line while the owner wasn't taking it in, and it was marked delivered.
        from agora_sidecar.presence import RETRY_AFTER
        clock = [1_000_000.0]
        self.presence.clock = lambda: clock[0]
        find = self.presence.find_owner("correspondent", "Alder County sent records (1 file).",
                                        {"kind": "mail", "id": "foia_1"})
        await self.presence.handle({"type": "find", "action": "unseen", "id": find["id"], "how": "in_person"})
        self.assertEqual(find["status"], "missed")
        self.assertEqual([m["id"] for m in self.presence.snapshot()["missed"]], [find["id"]])
        self.assertIn("You missed this", self.presence.chat_events("correspondent")[-1][1]["text"])
        # One more try, RETRY_AFTER later while the owner is here; a "delivered" with no acknowledgement is a miss.
        await self.presence.tick()
        self.assertEqual(find["status"], "missed")
        clock[0] += RETRY_AFTER + 1
        await self.presence.tick()
        self.assertEqual(find["status"], "coming")
        await self.presence.handle({"type": "find", "action": "delivered", "id": find["id"], "how": "in_person"})
        self.assertEqual((find["status"], find.get("retry_at")), ("missed", None))
        clock[0] += RETRY_AFTER + 1
        await self.presence.tick()
        self.assertEqual(find["status"], "missed")  # tried twice: it stays in the list
        # Opened from the Missed list: the owner has it now.
        await self.presence.handle({"type": "find", "action": "opened", "id": find["id"]})
        self.assertEqual((find["status"], find["how"]), ("delivered", "missed_list"))
        self.assertEqual(self.presence.snapshot()["missed"], [])

    async def test_no_phone_paired_no_promise_of_a_text(self):
        genesis = self.charter.get("genesis")
        store = ContractorStore("genesis")
        self.relay.paired = False
        told = await run_tool_async(genesis, self.charter, store, "watch", {"what": "run", "agent": "builder",
                                    "about": "the boardwalk"}, turn={}, watches=self.watches)
        self.assertNotIn("phone", told.text.replace("no phone is paired", ""))
        self.assertIn("waiting in their Missed list", told.text)
        self.assertIn("not paired", "\n".join(self.presence.phone_line(genesis)))
        self.assertFalse(self.presence.snapshot()["phone"])
        self.relay.paired = True
        self.watches.cancel(self.watches.active("genesis")[0]["id"], "you")
        told = await run_tool_async(genesis, self.charter, store, "watch", {"what": "run", "agent": "builder",
                                    "about": "the boardwalk"}, turn={}, watches=self.watches)
        self.assertIn("texts their phone", told.text)
        self.assertIn("paired", "\n".join(self.presence.phone_line(genesis)))

    async def test_approvals_threads_and_other_desks(self):
        approval = self.charter.propose_task(self.charter.get("builder"), {"title": "Warmer lamps", "brief": "Make "
                                             "the jetty lamps warmer and check the dusk view.", "budget_usd": 1.0})
        self.watches.add("builder", "approval", ref=approval["id"], about="lamps")
        self.watches.observe({"type": "approvals", "pending": 1, "items": [approval]})
        self.assertEqual(len(self.finds()), 0)  # still pending: nothing
        self.watches.observe({"type": "approvals", "items": [{**approval, "status": "approved"}]})
        self.assertIn("was approved", self.finds()[-1]["message"])
        from agora_sidecar.board import Board
        self.watches.board = Board(self.charter)
        item = self.watches.board.post("genesis", "The lamps", "Ask the Mason how the lamps go", assignee="builder")
        self.watches.add("genesis", "item", ref=item["id"], about="the lamps talk")
        with self.assertRaises(Exception):
            self.watches.add("correspondent", "item", ref=item["id"], about="not hers")
        self.watches.observe({"type": "board", "items": [{"id": item["id"], "state": "verified"}]})
        self.assertEqual(self.finds()[-1]["message"], "The board item “The lamps” was done and checked.")
        # Another desk's record (the Lab's): event() fires the watches on it.
        from agora_sidecar import watches as module
        module.register_kind("lab", lambda who, ref: f"Lab run {ref}")
        self.addCleanup(module.EXTRA_KINDS.pop, "lab", None)
        self.watches.add("lab", "lab", ref="lab_7", about="the rows export")
        self.assertEqual(self.watches.event("lab", "lab_7", "finished", detail="12 findings. Details follow."), 1)
        self.assertEqual(self.finds()[-1]["message"], "“Lab run lab_7”: finished. 12 findings.")
        self.assertEqual(self.finds()[-1]["card"], {"kind": "lab", "id": "lab_7"})

    async def test_mail_matches_are_judged_once_and_auto_replies_only_go_in_the_brief(self):
        self.mail.messages = {5: {"uid": 5, "from": "Old", "subject": "FOIA from before", "category": "important"}}
        watch = self.watches.add("correspondent", "mail", query="foia", about="FOIA replies", check_substance=True)
        self.assertEqual(watch["since_uid"], 5)  # only mail that arrives from now on
        self.mail.messages[6] = {"uid": 6, "from": "VT Dept of Natural Resources", "address": "records@dnr.state.example",
                                 "subject": "RE: FOIA request 2026-52", "category": "important", "reason": "a reply"}
        self.mail.messages[7] = {"uid": 7, "from": "State Parks Office", "address": "noreply@parks.state.example",
                                 "subject": "Automatic reply: FOIA received", "category": "later", "reason": "auto"}
        self.mail.messages[8] = {"uid": 8, "from": "Shop", "subject": "Sale", "category": "promotions"}
        self.mail.messages[9] = {"uid": 9, "from": "Agency", "subject": "FOIA", "category": ""}  # not sorted yet
        self.watches.observe({"type": "mail"})
        self.watches.observe({"type": "mail"})  # a second broadcast meanwhile judges nothing twice
        for _ in range(20):
            await asyncio.sleep(0)
        finds = {f["message"]: f for f in self.finds()}
        self.assertEqual(len(finds), 2)
        real = finds["Mail from VT Dept of Natural Resources: “RE: FOIA request 2026-52”."]
        self.assertEqual((real["urgency"], real["status"]), ("needs_you", "coming"))
        auto = finds["An automatic reply came from State Parks Office: “Automatic reply: FOIA received”."]
        self.assertEqual((auto["urgency"], auto["status"]), ("news", "batched"))
        self.assertEqual(self.watches.get(watch["id"])["status"], "watching")  # mail watches stand
        self.assertEqual(self.watches.judge_spend["calls"], 2)
        # Once sorted, the last one is matched too, once.
        self.mail.messages[9]["category"] = "important"
        self.watches.observe({"type": "mail"})
        for _ in range(20):
            await asyncio.sleep(0)
        self.assertEqual(len(self.finds()), 3)

    async def test_time_watches_fire_on_the_tick_and_others_expire(self):
        now = datetime.now(timezone.utc)
        clock = [now]
        self.watches.clock = lambda: clock[0]
        soon = (now + timedelta(minutes=5)).astimezone().replace(tzinfo=None).isoformat(timespec="minutes")
        self.watches.add("genesis", "time", at=soon, about="call the county office")
        with self.assertRaises(WatchError):
            self.watches.add("genesis", "time", at="2020-01-01T10:00", about="the past")
        await self.watches.tick()
        self.assertEqual(len(self.finds()), 0)
        clock[0] = now + timedelta(minutes=6)
        await self.watches.tick()
        self.assertEqual(self.finds()[-1]["message"], "Reminder: call the county office")
        self.watches.add("builder", "run", ref="run_1", about="stairs")
        clock[0] = now + timedelta(days=15)
        await self.watches.tick()
        self.assertEqual(self.watches.active(), [])


class Rounds(Base):
    async def test_rounds_list_watches_follow_up_a_stalled_one_and_skip_a_quiet_round(self):
        from agora_sidecar import oversight
        from agora_sidecar.rounds import Rounds as GenesisRounds
        from agora_sidecar.board import Board
        oversight.set_caps({"rounds": 0.5})
        quiet = (datetime.now(timezone.utc) - timedelta(minutes=40)).isoformat(timespec="seconds")
        self.runs.snapshots["run_1"]["updated_at"] = quiet
        watch = self.watches.add("genesis", "run", ref="run_1", about="the stairs")
        records = []

        async def told(payload):
            records.append(payload)
        board = Board(self.charter, told, fake=True)
        self.agent.board = board
        rounds = GenesisRounds(self.charter, self.runs, self.agent, board, told, fake=True)
        rounds.watches = self.watches
        genesis = self.charter.get("genesis")
        actions, reports = rounds.options(genesis)
        self.assertIn("follow_up", actions)
        facts = rounds.facts(genesis, reports)
        self.assertIn(watch["id"], facts)
        self.assertIn("STALLED", facts)
        # The run ended: one round about it, then a quiet agora (the watch on the ended run only armed) brings none,
        # however long since (DECISIONS 271).
        rounds.started, rounds.last_at = rounds.clock() - 1200, rounds.clock() - 900  # a round 15 minutes ago
        self.assertEqual(rounds.due(), "")  # the first look takes the agora as it is (the run's hour isn't up)
        self.runs.snapshots["run_1"]["status"] = "completed"
        self.assertEqual(rounds.due(), "changed")
        await rounds.tick()
        rounds.last_at = None
        self.assertEqual((rounds.due(), rounds.running(), len(rounds.history())), ("", [], 1))


class BuilderSummaries(unittest.TestCase):
    def test_the_whole_reason_reaches_builders_context(self):
        reason = ("Finished without changing anything. " + "The crew read the jetty module first. " * 8
                  + "They stopped because the lamps were already at 2700 K, the warmest the palette allows.")
        runner = SimpleNamespace(runs=SimpleNamespace(snapshots={"run_9": run("run_9", "completed", detail=reason)}),
                                 _unfinished=lambda r: False)
        lines = task_module.TaskRunner.recent_work(runner, "builder")
        self.assertIn("the warmest the palette allows.", lines[0])
        long = task_module.finish_summary("A sentence here. " * 400)
        self.assertLess(len(long), task_module.SUMMARY_CHARS + 120)
        self.assertIn("the rest", long)


class OverTheWire(unittest.IsolatedAsyncioTestCase):
    """The world's side: the greeting carries watches and finds; presence says where the owner is; Genesis sets a
    watch in conversation, the run ends, Genesis is sent to find the owner, and the delivery lands in its chat."""

    async def asyncSetUp(self):
        from websockets.asyncio.server import serve
        from agora_sidecar.server import Sidecar
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        os.environ["AGORA_RUN_SPEED"] = "200"
        self.addCleanup(os.environ.pop, "AGORA_RUN_SPEED", None)
        self.sidecar = Sidecar("secret", fake=True)
        grant(self.sidecar.charter, WATCH, *AGENTS)
        grant(self.sidecar.charter, FIND, *AGENTS)
        self.server = await serve(self.sidecar.handle, "127.0.0.1", 0)
        self.url = f"ws://127.0.0.1:{self.server.sockets[0].getsockname()[1]}"

    async def asyncTearDown(self):
        await self.sidecar.conversations.settle()
        self.server.close()
        await self.server.wait_closed()

    async def recv_until(self, ws, kind, check=lambda m: True):
        while True:
            message = json.loads(await asyncio.wait_for(ws.recv(), timeout=5))
            if message["type"] == kind and check(message):
                return message

    async def test_a_watch_set_in_conversation_brings_genesis_over(self):
        from websockets.asyncio.client import connect
        async with connect(self.url) as ws:
            await ws.send(json.dumps({"type": "auth", "token": "secret"}))
            self.assertEqual((await self.recv_until(ws, "watches"))["items"], [])
            await self.recv_until(ws, "finds")
            await ws.send(json.dumps({"type": "presence", "idle_seconds": 1, "place": "lodge", "busy": ""}))
            await ws.send(json.dumps({"type": "start_sample_run", "contractor_id": "builder"}))
            await self.recv_until(ws, "run", lambda m: m["status"] == "running")
            await ws.send(json.dumps({"type": "say", "contractor_id": "genesis", "request_id": "r1",
                                      "text": "watch builder"}))
            watches = await self.recv_until(ws, "watches", lambda m: m["items"])
            self.assertEqual(watches["items"][0]["agent_id"], "genesis")
            self.assertEqual(self.sidecar.presence.place, "lodge")
            finds = await self.recv_until(ws, "finds", lambda m: m["items"])
            find = finds["items"][0]
            self.assertEqual((find["walker"], find["status"]), ("genesis", "coming"))
            self.assertIn("Sample: add a fountain", find["message"])
            await ws.send(json.dumps({"type": "find", "action": "delivered", "id": find["id"], "how": "in_person",
                                      "ack": "spoke"}))
            history = await self.recv_until(ws, "history", lambda m: m["contractor_id"] == "genesis")
            self.assertEqual(history["messages"][-1]["tool"], "find")
            # The owner cancels a watch from the world.
            await ws.send(json.dumps({"type": "say", "contractor_id": "genesis", "request_id": "r2",
                                      "text": "remind me at 23:59: stretch"}))
            pending = await self.recv_until(ws, "watches", lambda m: any(w["status"] == "watching" for w in m["items"]))
            reminder = next(w for w in pending["items"] if w["status"] == "watching")
            await ws.send(json.dumps({"type": "watches", "action": "cancel", "id": reminder["id"]}))
            await self.recv_until(ws, "watches", lambda m: all(w["status"] != "watching" for w in m["items"]))


if __name__ == "__main__":
    unittest.main()


class BeforeTheRunStarts(Base):
    async def test_a_watch_on_a_task_just_asked_for_follows_it_from_its_request_to_its_run(self):
        # Eval #5: "yes, retry it" files the Mason's task; its run starts a moment later. The watch set in between
        # attaches to the request, then follows the run, and fires when that run ends.
        self.runs.snapshots.clear()
        mason = self.charter.get("builder")
        approval = self.charter.request_task_for(self.charter.get("genesis"), mason, {
            "title": "Retry the boardwalk", "brief": "Retry the boardwalk at the Post with half steps, as asked."})
        watch = self.watches.add("genesis", "run", agent="builder", about="the boardwalk retry")
        self.assertEqual((watch["kind"], watch["ref"], watch["awaits"]), ("run", approval["id"], "run"))
        started = run("run_9", approval_id=approval["id"])
        self.watches.observe({"type": "run", **started})
        self.assertEqual((self.watches.get(watch["id"])["ref"], self.watches.get(watch["id"])["status"]),
                         ("run_9", "watching"))
        self.watches.observe({"type": "run", **run("run_9", status="failed", detail="The walk-probe failed.",
                                                    approval_id=approval["id"])})
        self.assertEqual(self.watches.get(watch["id"])["status"], "fired")
        self.assertIn("stopped: The walk-probe failed.", self.finds()[-1]["message"])

    async def test_a_request_turned_down_ends_its_watch_and_no_request_still_refuses(self):
        self.runs.snapshots.clear()
        mason = self.charter.get("builder")
        with self.assertRaises(WatchError):
            self.watches.add("genesis", "run", agent="builder", about="nothing asked yet")
        approval = self.charter.request_task_for(self.charter.get("genesis"), mason, {
            "title": "Retry the boardwalk", "brief": "Retry the boardwalk at the Post with half steps, as asked."})
        watch = self.watches.add("genesis", "run", agent="builder", about="the retry")
        self.charter.resolve(approval["id"], "reject")
        self.watches.observe({"type": "approvals", "items": self.charter.approvals()})
        self.assertEqual(self.watches.get(watch["id"])["status"], "fired")


class RefusedStep(Base):
    """A refusal that names its step (ToolResult.next_step) can't end the turn as if it were done (DECISIONS 266)."""

    async def turn(self, *script):
        from agora_sidecar.agent import ClaudeAgent, opens_turn
        from test_sidecar import ScriptedClient, message
        agent = ClaudeAgent(self.charter)
        agent.watches = self.watches
        agent.client = ScriptedClient(*(message(content, stop) for content, stop in script))
        store = ContractorStore("genesis")

        async def emit(_):
            pass

        await agent.turn(self.charter.get("genesis"), store, "watch my mail for the FOIA replies", emit)
        saved = store.load_messages()
        self.assertEqual(sum(1 for m in saved if opens_turn(m)), 1, "the server's ask opens no turn of its own")
        return agent.client.requests, display_history(saved)

    async def test_a_refused_mail_watch_is_asked_about_once_when_its_step_was_not_made(self):
        watch = [{"type": "tool_use", "id": "toolu_1", "name": "watch",
                  "input": {"what": "mail", "query": "FOIA", "about": "FOIA replies"}}]
        said = [{"type": "text", "text": "I'll watch your mail."}]
        requests, shown = await self.turn((watch, "tool_use"), (said, "end_turn"), (said, "end_turn"))
        self.assertEqual(len(requests), 3, "asked again once, then the turn ends")
        ask = requests[2]["messages"][-1]["content"][0]["text"]
        self.assertIn("`delegate_job`", ask)
        self.assertIn("Not watching", ask)
        self.assertEqual([entry["role"] for entry in shown], ["user", "assistant", "assistant"])

    async def test_no_second_ask_once_the_named_step_was_made(self):
        watch = [{"type": "tool_use", "id": "toolu_1", "name": "watch",
                  "input": {"what": "mail", "query": "FOIA", "about": "FOIA replies"}}]
        delegate = [{"type": "tool_use", "id": "toolu_2", "name": "delegate_job",
                     "input": {"who": "correspondent", "goal": "watch my mail for the FOIA replies"}}]
        done = [{"type": "text", "text": "The Mailman is setting the watch."}]
        requests, _ = await self.turn((watch, "tool_use"), (delegate, "tool_use"), (done, "end_turn"))
        self.assertEqual(len(requests), 3)
