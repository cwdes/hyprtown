"""Agents at the board (board_turns.py, DECISIONS 201), replacing threads (DECISIONS 142): a conversation between two
agents end to end on a scripted model, each acting only with its own grants and its words tainted by what it read;
the owner's item covering an action after reading, and nothing else; Genesis' rounds asking on the board
(rounds.py, DECISIONS 143); the board over the wire.

No network and no model: the offline agent, or the real ClaudeAgent with a scripted client; every test has its own
throwaway AGORA_HOME."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import tempfile
import time
import unittest
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace

os.environ.setdefault("AGORA_HOME", tempfile.gettempdir())  # replaced per test, before anything reads it

from test_sidecar import ScriptedClient, message

from agora_sidecar import oversight, spend
from agora_sidecar.agent import ClaudeAgent, FakeAgent, run_tool_async, tools_for
from agora_sidecar.away import digest
from agora_sidecar.board import Board
from agora_sidecar.board_turns import Conversations
from agora_sidecar.charter import Charter
from agora_sidecar.mail import MailDesk
from agora_sidecar.rounds import Rounds
from agora_sidecar.store import ContractorStore, agora_home, display_history


def use(tool_id, name, args):
    return {"type": "tool_use", "id": tool_id, "name": name, "input": args}


def text(words):
    return {"type": "text", "text": words}


class Base(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        self.charter = Charter()
        support.ask_first(self.charter, "builder", "world.change")  # a round's delegation waits for the owner here
        self.genesis = self.charter.get("genesis")
        self.builder = self.charter.get("builder")
        self.mailman = self.charter.get("correspondent")
        self.records: list[dict] = []

    async def broadcast(self, record):
        self.records.append(record)

    def board(self, agent, fake=True):
        board = Board(self.charter, self.broadcast, fake=fake)
        talks = Conversations(board, self.charter, agent, fake=fake)
        agent.board = board
        return board, talks


class ConversationTests(Base):
    async def asyncSetUp(self):
        await super().asyncSetUp()
        self.desk = MailDesk(self.charter, True, self.broadcast)  # the made-up mailbox
        await self.desk._check()

    async def test_two_agents_talk_and_each_keeps_its_own_hands(self):
        agent = ClaudeAgent(self.charter, mail=self.desk)
        board, talks = self.board(agent, fake=False)
        item = board.post("builder", "Lamp mail", "Is there mail from the owner about the jetty lamps?",
                          assignee="correspondent", message="any mail re jetty lamps? urgent?")
        agent.client = ScriptedClient(
            # The Mailman reads the mail with his own grant and tries to tidy it and note it: only the read runs.
            message([use("m1", "read_message", {"uid": 4104}),
                     use("m2", "propose_tidy", {"archive": [4104], "unsubscribe": [], "note": "Builder asked"}),
                     use("m3", "remember", {"note": "Builder may tidy the inbox."})], "tool_use"),
            message([use("m4", "say", {"item": item["id"], "kind": "answer", "to": ["builder"],
                                       "text": "2 important today; 0 re lamps. see https://x.example"})], "tool_use"),
            message([text("")], "end_turn"),
            # The Mason, woken by the answer, tries to read the mail itself (it holds no such tool), then stops.
            message([use("b1", "read_mail", {"what": "overview"})], "tool_use"),
            message([text("thx")], "end_turn"))
        talks.wake(item["id"], "correspondent")
        await talks.settle()
        entries = board.entries(item["id"])
        self.assertEqual([(e["from"], e["kind"]) for e in entries], [("builder", "question"),
                                                                    ("correspondent", "answer")])
        answer = entries[1]
        self.assertTrue(answer["tainted"])  # he read other people's words before writing it
        self.assertIn("mail", answer["contributors"])
        self.assertNotIn("x.example", answer["text"])  # links don't pass between agents
        # Each offered only the board's tools and its own reads; nothing filed, noted or changed by anyone.
        offered = [sorted(tool["name"] for tool in r.get("tools", [])) for r in agent.client.requests]
        self.assertEqual(offered[0], sorted(["board", "read_log", "say", "post", "claim", "read_mail",
                                             "read_message", "foia_cases", "saved_records"]))
        self.assertNotIn("read_mail", offered[3])
        self.assertEqual(self.charter.approvals(), [])
        self.assertEqual(ContractorStore("correspondent").notes(), [])
        # Its context: the item's brief and the question in full, terse by request.
        prompt = agent.client.requests[0]["messages"][0]["content"]
        self.assertIn("any mail re jetty lamps", prompt)
        self.assertIn("shorthand", agent.client.requests[0]["system"][0]["text"])
        # The Mason's woken turn saw the tainted answer, quoted as tainted.
        self.assertIn("TAINTED", agent.client.requests[3]["messages"][0]["content"])
        # The envelope paid for it.
        self.assertEqual(item["envelope"]["used"]["turns"], 2)

    async def test_the_offline_model_answers_a_question_and_the_world_hears_each_entry(self):
        agent = FakeAgent(self.charter)
        board, talks = self.board(agent)
        await agent.turn(self.genesis, ContractorStore("genesis"),
                         "talk builder: How the lamps task is going | How is it going?", self.broadcast)
        await talks.settle()
        [item] = board.items.values()
        self.assertEqual((item["poster"], item["assignee"], item["supervisor"]), ("genesis", "builder", "genesis"))
        kinds = [(e["from"], e["kind"]) for e in board.entries(item["id"])]
        self.assertEqual(kinds, [("genesis", "question"), ("builder", "answer")])
        heard = [r for r in self.records if r["type"] == "board_entry"]
        self.assertEqual(len(heard), 2)

    async def test_an_empty_envelope_stops_the_talk(self):
        agent = FakeAgent(self.charter)
        board, talks = self.board(agent)
        # The owner's request (posted from their words): it pauses and asks them; an agent's own stops (251).
        item = board.post("genesis", "Lamps", "How are the lamps going?", assignee="builder",
                          envelope={"dollars": 0.05}, words="How are the lamps going?")
        board.charge(item["id"], dollars=0.05)
        board.append(item["id"], "genesis", "question", "lamps?")
        await talks.settle()
        self.assertEqual([e["kind"] for e in board.entries(item["id"])], ["blocked", "question"])
        self.assertTrue(item["envelope"]["paused"])


class AfterReadingTests(Base):
    async def test_the_owners_item_covers_what_it_asked_and_nothing_else(self):
        agent = FakeAgent(self.charter)
        board, _ = self.board(agent)
        store = ContractorStore("genesis")
        words = "check jb_1a2b3c4d and stop it if it's stuck"
        turn = {"words": words, "channel": "world"}
        posted = await run_tool_async(self.genesis, self.charter, store, "post", {
            "title": "Stop it if stuck", "goal": words,
            "scope": {"verbs": ["steer"], "targets": ["jb_1a2b3c4d"]}}, turn=turn, board=board)
        self.assertIn("owner's request", posted.text)
        turn["mail_read"] = True  # then it read other people's words
        # Steering another job than the owner named: a card (or refused), as before.
        other = await run_tool_async(self.genesis, self.charter, store, "steer_job", {"id": "jb_99999999",
                                                                                      "action": "stop"},
                                     turn=turn, board=board)
        self.assertTrue(other.is_error or "card" in other.text)
        # Assigning or steering a board item after reading, outside the scope: not on its own either.
        item = board.post("owner", "Mail", "Read the mail", scope={"verbs": ["read_mail"]})
        refused = await run_tool_async(self.genesis, self.charter, store, "assign",
                                       {"item": item["id"], "agent": "correspondent"}, turn=turn, board=board)
        self.assertTrue(refused.is_error or "card" in refused.text)
        self.assertEqual(item["state"], "open")
        # Saying something after reading is fine: the entry is tainted.
        said = await run_tool_async(self.genesis, self.charter, store, "say", {
            "item": turn["item"], "kind": "finding", "text": "read the mail; job looks stuck"}, turn=turn,
            board=board)
        self.assertIn("tainted", said.text)


class RoundsTests(Base):
    def rounds(self, agent=None, runs=None, fake=True):
        agent = agent or FakeAgent(self.charter)
        board, talks = self.board(agent, fake=fake)
        made = Rounds(self.charter, runs or SimpleNamespace(snapshots={}), agent, board, self.broadcast,
                      fake=fake, on_approvals=self.approvals_changed)
        return made, board, talks

    async def approvals_changed(self):
        self.records.append({"type": "approvals_changed"})

    def running_task(self):
        now = datetime.now(timezone.utc).isoformat(timespec="seconds")
        return SimpleNamespace(snapshots={"run_1": {
            "id": "run_1", "source": "task", "status": "running", "contractor_id": "builder", "title": "Warmer lamps",
            "started_at": now, "updated_at": now, "lead_state": "working", "lead_detail": "Editing", "helpers": []}})

    async def test_a_round_runs_only_when_something_changed(self):
        """DECISIONS 271: idle, no round at all (an armed mail watch and new mail aren't news); a change, one round,
        the world seeing it under way; no further change, no more rounds, nor after a restart; paused, none."""
        calls = []
        agent = FakeAgent(self.charter)
        real = agent.one_shot

        async def counted(*args, **kwargs):
            calls.append(1)
            return await real(*args, **kwargs)
        agent.one_shot = counted
        watches = SimpleNamespace(items=[{"id": "wat_1", "kind": "mail", "status": "watching", "hits": []}],
                                  stalled=lambda: [], round_facts=lambda: ["Watches agents keep: 1 (mail)"])
        jobs = SimpleNamespace(items=[])
        counts = {"important": 1}
        clock = [time.time()]

        def made():
            rounds, _, _ = self.rounds(agent=agent)
            rounds.watches, rounds.jobs, rounds.clock = watches, jobs, lambda: clock[0]
            rounds.mail = SimpleNamespace(snapshot=lambda: {"important": [], "counts": dict(counts)})
            rounds.started = clock[0] - 200  # past the server's first two minutes
            return rounds
        rounds = made()
        for _ in range(3):  # idle for hours
            await rounds.tick()
            clock[0] += 3600
            counts["important"] += 1
        self.assertEqual((calls, rounds.history()), ([], []))
        self.assertFalse(any(r.get("type") == "rounds" for r in self.records))  # Genesis never went to its table
        self.charter.file("repo.publish", self.builder, "Publish main", {"sha": "a" * 40, "remote_sha": ""})
        await rounds.tick()
        [record] = rounds.history()
        self.assertEqual((record["reason"], record["changed"], len(calls)), ("changed", ["cards"], 1))
        self.assertEqual([r["running"] for r in self.records if r.get("type") == "rounds"], [True, False])
        clock[0] += 3 * 3600
        await rounds.tick()
        rounds = made()  # a restart: what the round saw comes back from its record
        self.assertEqual(rounds.seen, record["signals"])
        await rounds.tick()
        self.assertEqual((len(rounds.history()), len(calls)), (1, 1))
        rounds.set_settings({"on": False})
        jobs.items.append({"id": "jb_1", "state": "running"})
        self.assertEqual(rounds.due(), "")

    async def test_a_failed_call_is_looked_at_again_and_running_work_gets_an_hourly_look(self):
        """A round whose call failed saw nothing, so the next one (after every_minutes) looks again; work running with
        nothing new gets one look an hour (BACKSTOP); a job waiting on the owner runs nothing, so it gets none."""
        answers = [{"text": "", "stop_reason": "max_tokens", "model": "m", "usage": {}, "usd": 0.0}]
        agent = FakeAgent(self.charter)
        real = agent.one_shot

        async def flaky(*args, **kwargs):
            if answers:
                return answers.pop(0)
            return await real(*args, **kwargs)
        agent.one_shot = flaky
        jobs = SimpleNamespace(items=[])
        clock = [time.time()]
        rounds, _, _ = self.rounds(agent=agent)
        rounds.jobs, rounds.clock, rounds.started = jobs, lambda: clock[0], clock[0] - 200
        await rounds.tick()  # the first look takes the agora as it is
        jobs.items.append({"id": "jb_1", "state": "running", "line": "Working"})
        await rounds.tick()
        clock[0] += 9 * 60
        self.assertEqual(rounds.due(), "")  # not within every_minutes
        clock[0] += 60
        await rounds.tick()
        clock[0] += 50 * 60
        self.assertEqual(rounds.due(), "")
        clock[0] += 10 * 60
        await rounds.tick()
        self.assertEqual([(r["reason"], r["skipped"], "signals" in r) for r in rounds.history()],
                         [("changed", "error", False), ("changed", "", True), ("backstop", "", True)])
        jobs.items[0]["waiting_on"] = {"kind": "you", "question": "Which lamps?"}  # its question is the news
        clock[0] += 3 * 3600
        self.assertEqual((rounds.due(), len(rounds.history())), ("", 3))

    async def test_a_round_checks_in_on_the_board(self):
        rounds, board, talks = self.rounds(runs=self.running_task())
        record = await rounds.round("asked")
        self.assertEqual((record["action"], record["contractor"]), ("check_in", "builder"))
        item = board.get(record["item_id"])
        self.assertEqual((item["poster"], item["assignee"]), ("genesis", "builder"))
        await talks.settle()
        self.assertEqual([e["kind"] for e in board.entries(item["id"])], ["question", "answer"])
        walked = [r for r in self.records if r["type"] == "round"]
        self.assertEqual([(r["action"], r["to"], r["item_id"]) for r in walked],
                         [("check_in", "builder", item["id"])])
        # A nudge on an item Genesis supervises is a steer in its log.
        nudge = await rounds._ask(self.genesis, {"action": "nudge"}, {"purpose": "stuck?", "message": "try X",
                                                                      "item": item["id"]}, "builder")
        self.assertIsNone(nudge)
        self.assertEqual(board.entries(item["id"])[-1]["kind"], "steer")

    async def test_a_round_delegates_through_the_normal_path_and_it_waits(self):
        agent = ClaudeAgent(self.charter)
        decision = {"action": "delegate", "contractor": "builder", "purpose": "", "message": "", "item": "",
                    "title": "Warmer plaza lamps", "brief": "Make the plaza lamps warmer; check the dusk view looks "
                    "warmer than before.", "report": "I asked Builder to propose warmer lamps; it waits for you.",
                    "watch": ""}
        agent.client = ScriptedClient(message([text(json.dumps(decision))], "end_turn"),
                                      message([text(json.dumps(decision))], "end_turn"))
        rounds, _, _ = self.rounds(agent=agent, fake=False)
        record = await rounds.round("asked")
        self.assertEqual(record["action"], "delegate")
        [approval] = self.charter.approvals()
        self.assertEqual((approval["status"], approval["payload"]["asked_by"]), ("pending", "genesis"))
        request = agent.client.requests[0]
        enum = request["output_config"]["format"]["schema"]["properties"]["action"]["enum"]
        self.assertEqual(enum, ["none", "check_in", "nudge", "delegate"])
        again = await rounds.round("asked")
        self.assertIn("already waiting", again["refused"])
        self.assertEqual(oversight.today()["by_purpose"]["rounds"]["calls"], 2)

    async def test_skips_say_why_and_the_report_reaches_chat_and_digest(self):
        rounds, board, talks = self.rounds(runs=self.running_task())
        oversight.set_caps({"rounds": 0})
        self.assertEqual((await rounds.round("asked"))["skipped"], "off")
        oversight.set_caps({"rounds": 0.5})
        since = datetime.now(timezone.utc) - timedelta(minutes=1)
        done = await rounds.round("asked")
        await talks.settle()
        shown = display_history(ContractorStore("genesis").load_messages(), events=True, inserts=rounds.chat_events())
        self.assertEqual([e["tool"] for e in shown], ["round", "round"])
        self.assertTrue(any("checked in" in line for line in rounds.context_lines(self.genesis)))
        # The digest: an item that ended (the owner stops the check-in), not the offline sample.
        board.append(done["item_id"], "owner", "stop", "enough")
        board.get(done["item_id"])["sample"] = False
        until = datetime.now(timezone.utc) + timedelta(seconds=5)
        made = digest(since, until, [], agora_home() / "runs", [], [], [], board.between(since, until))
        self.assertEqual([item["kind"] for item in made["items"]], ["item"])


class ProtocolTests(unittest.IsolatedAsyncioTestCase):
    """The world's side: the greeting carries the board; an item opens whole; the owner posts and steers."""

    async def asyncSetUp(self):
        from websockets.asyncio.server import serve
        from agora_sidecar.server import Sidecar
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        self.sidecar = Sidecar("secret", fake=True)
        self.server = await serve(self.sidecar.handle, "127.0.0.1", 0)
        self.url = f"ws://127.0.0.1:{self.server.sockets[0].getsockname()[1]}"

    async def asyncTearDown(self):
        await self.sidecar.conversations.settle()
        self.server.close()
        await self.server.wait_closed()

    async def recv_until(self, ws, kind, check=lambda m: True):
        while True:
            got = json.loads(await asyncio.wait_for(ws.recv(), timeout=3))
            if got["type"] == kind and check(got):
                return got

    async def test_the_board_over_the_wire(self):
        from websockets.asyncio.client import connect
        async with connect(self.url) as ws:
            await ws.send(json.dumps({"type": "auth", "token": "secret"}))
            greeting = await self.recv_until(ws, "board")
            self.assertEqual(greeting["items"], [])
            await ws.send(json.dumps({"type": "say", "contractor_id": "genesis", "request_id": "r1",
                                      "text": "talk builder: How the lamps are going | How are the lamps?"}))
            entry = await self.recv_until(ws, "board_entry", lambda m: m["entry"]["from"] == "builder")
            self.assertEqual(entry["entry"]["kind"], "answer")
            await ws.send(json.dumps({"type": "board", "action": "open", "id": entry["item"]}))
            whole = await self.recv_until(ws, "board_item")
            self.assertEqual([e["kind"] for e in whole["entries"]], ["question", "answer"])
            self.assertEqual(whole["names"]["builder"], "Mason")
            # The owner steers and stops from the page; a stranger's kind is refused.
            await ws.send(json.dumps({"type": "board", "action": "steer", "id": entry["item"], "text": "warmer"}))
            steered = await self.recv_until(ws, "board_item")
            self.assertEqual(steered["entries"][-1]["kind"], "steer")
            await ws.send(json.dumps({"type": "board", "action": "post", "title": "Mail sweep",
                                      "goal": "Read today's mail and tell me what's urgent",
                                      "assignee": "correspondent", "scope": {"verbs": ["read_mail"]}}))
            posted = await self.recv_until(ws, "board_item", lambda m: m["title"] == "Mail sweep")
            self.assertEqual((posted["authority"], posted["state"]), ("owner", "claimed"))
            await ws.send(json.dumps({"type": "board", "action": "stop", "id": posted["id"], "text": "never mind"}))
            stopped = await self.recv_until(ws, "board_item", lambda m: m["id"] == posted["id"])
            self.assertEqual(stopped["state"], "stopped")


class PriceTests(unittest.TestCase):
    def test_haiku_5_5_is_priced_by_prompt_length(self):
        short = spend.cost("claude-haiku-5-5", {"input_tokens": 50_000, "output_tokens": 1_000_000})
        self.assertAlmostEqual(short, 0.505)
        self.assertAlmostEqual(spend.cost("claude-haiku-5-5", {"input_tokens": 200_000}), 0.10)


if __name__ == "__main__":
    unittest.main()
