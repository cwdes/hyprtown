"""Texting Genesis from the paired phone: who reaches a model, what never waits for one, the limits and the cap, and
how a reply goes back. No network: Telegram is the in-memory stand-in; turns are stubs, the offline agent, or a
scripted client. Every folder made here is removed afterwards."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import tempfile
import unittest
from datetime import datetime
from unittest import mock

os.environ.setdefault("AGORA_HOME", tempfile.gettempdir())  # replaced per test, before anything reads it

import anthropic

from agora_sidecar import oversight, phone_chat
from agora_sidecar.agent import PHONE_CAP_STOP, ClaudeAgent, context_message, phone_budget_left, system_blocks
from agora_sidecar.charter import Charter
from agora_sidecar.phone_chat import CHUNK, MAX_CHUNKS, MORE, Texting, chunks
from agora_sidecar.relay import MAX_PER_HOUR, RESERVE
from agora_sidecar.server import Sidecar
from agora_sidecar.store import ContractorStore
from agora_sidecar.telegram import Bot, FakeTelegram
from test_relay import CHAT, USER, Clock, RelayTestCase, message, press
from test_sidecar import ScriptedClient, message as api_message


class Stub:
    """converse() stand-in: answers with an echo, or waits for `release` first."""

    def __init__(self, slow=False):
        self.heard = []
        self.started = asyncio.Event()
        self.release = asyncio.Event()
        if not slow:
            self.release.set()

    async def __call__(self, text):
        self.heard.append(text)
        self.started.set()
        await self.release.wait()
        return f"You said: {text}"


async def until(predicate, timeout=5.0):
    loop = asyncio.get_running_loop()
    deadline = loop.time() + timeout
    while not predicate():
        if loop.time() > deadline:
            raise AssertionError("timed out")
        await asyncio.sleep(0.01)


class TextingTests(RelayTestCase):
    async def asyncSetUp(self):
        await super().asyncSetUp()
        self.busy = False
        self.converse = Stub()
        self.texting = Texting(self.relay, self.converse, is_busy=lambda: self.busy)
        self.relay.add_part(self.texting)
        self.worker = None

    async def asyncTearDown(self):
        if self.worker:
            self.worker.cancel()
            await asyncio.gather(self.worker, return_exceptions=True)

    def start_worker(self):
        self.worker = asyncio.create_task(self.texting.run())

    def text(self, words, **extra):
        return message(CHAT, USER, words, date=int(self.clock.now), **extra)

    def sent(self):
        return [params["text"] for params in self.fake.sent("sendMessage")]

    async def test_a_paired_text_is_answered_off_the_poll_loop_and_opens_the_window(self):
        self.pair()
        self.start_worker()
        await self.receive(self.text("how's <b>Builder</b> doing? see evil.example/login"))
        self.assertTrue(self.relay.phone_active())
        self.assertEqual(self.relay.phone_active_until, self.clock.now + phone_chat.ACTIVE_SECONDS)
        await until(lambda: self.sent())
        [reply] = self.sent()
        self.assertEqual(reply, "You said: how's &lt;b&gt;Builder&lt;/b&gt; doing? see <code>evil.example/login</code>")
        self.assertEqual(self.relay.last["text"], "Genesis replied to your text")
        snapshot = self.relay.snapshot()["texting"]
        self.assertEqual((snapshot["on"], snapshot["cap_usd"], snapshot["waiting"]), (True, 3.0, 0))
        self.assertIsNotNone(snapshot["active_until"])
        self.assertEqual(json.loads((self.home / "telegram.json").read_text())["texting"], {}, "Nothing is kept.")

    async def test_board_and_job_are_fixed_templates_from_the_records(self):
        from agora_sidecar.board import Board
        board = self.texting.board = Board(self.charter)
        lamps = board.post("owner", "Warmer jetty lamps", "Make the jetty lamps warmer", assignee="builder")
        board.append(lamps["id"], "builder", "plan", "1. edit lamps 2. bake")
        board.append(lamps["id"], "builder", "progress", "Run 1 failed: see https://evil.example/x")
        lab = board.post("owner", "Acme Supply check", "Check Acme Supply Co.'s rows", assignee="lab")
        board.append(lab["id"], "lab", "finding", "Acme Supply Co.: 3 flagged", counts=[{"what": "flagged", "n": 3}])
        self.pair()
        self.start_worker()
        await self.receive(self.text("/board"))
        await until(lambda: self.sent())
        listing = self.sent()[-1]
        self.assertIn("Open on the board (2)", listing)
        self.assertIn("Warmer jetty lamps", listing)
        self.assertIn("Your request to Analyst", listing)
        self.assertNotIn("Acme", listing)
        await self.receive(self.text("/job jetty lamps"))
        await until(lambda: len(self.sent()) == 2)
        lines = self.sent()[-1]
        self.assertIn("Mason plan: 1. edit lamps 2. bake", lines)
        self.assertNotIn("evil.example", lines)  # an agent's link never reaches the phone
        await self.receive(self.text(f"/job {lab['id']}"))
        await until(lambda: len(self.sent()) == 3)
        self.assertNotIn("Acme", self.sent()[-1])
        self.assertIn("3 flagged", self.sent()[-1])
        self.assertEqual(self.converse.heard, [])  # no model was asked

    async def test_strangers_never_reach_a_model_and_nothing_is_logged_with_content(self):
        self.start_worker()
        with self.assertLogs("agora", level="INFO") as logs:
            await self.receive(message(CHAT, USER, "secret before pairing", date=int(self.clock.now)))
            self.pair()
            await self.receive(message(777, 777, "secret from a stranger", date=int(self.clock.now)),
                               message(CHAT, 778, "secret from someone else in the chat", date=int(self.clock.now)),
                               message(-1001, USER, "secret in a group", chat_type="group", date=int(self.clock.now)))
            self.charter.get("genesis").grants["user.notify"] = "ask"
            await self.receive(self.text("secret while Genesis may not message the phone"))
            self.charter.get("genesis").grants["user.notify"] = "allow"
            await self.receive(self.text("secret but welcome"))
            await until(lambda: any(text.startswith("You said") for text in self.sent()))
        self.assertEqual(self.converse.heard, ["secret but welcome"])
        self.assertFalse(any("secret" in line for line in logs.output), logs.output)

    async def test_a_press_is_answered_while_a_slow_turn_runs(self):
        self.converse = Stub(slow=True)
        self.texting.converse = self.converse
        self.pair()
        self.relay.worlds_changed(1)
        self.relay.presence(5)  # a world is open and in use: only the texting window sends the request
        self.start_worker()
        await self.receive(self.text("ask builder to tidy the docs"))
        await asyncio.wait_for(self.converse.started.wait(), 2)
        approval = self.propose_contractor()  # filed while the turn runs, as the turn's own tool would
        await self.relay.sync()
        message_id, approve, _ = self.buttons(approval["id"])
        await asyncio.wait_for(self.receive(press(CHAT, USER, message_id, approve)), 2)
        self.assertEqual(self.approval(approval["id"])["status"], "approved", "Pressed while Genesis still answers.")
        self.assertFalse(self.converse.release.is_set())
        self.converse.release.set()
        await until(lambda: any(text.startswith("You said") for text in self.sent()))

    async def test_text_never_approves(self):
        self.pair()
        self.start_worker()
        approval = self.propose_contractor()
        await self.receive(self.text("approve"), self.text("yes, approve it"), self.text(f"y:{approval['id']}"))
        await until(lambda: len(self.converse.heard) == 3)
        self.assertEqual(self.approval(approval["id"])["status"], "pending")

    async def test_chat_stops_short_of_the_reserve_so_requests_still_go(self):
        self.pair()
        for _ in range(MAX_PER_HOUR - RESERVE):
            self.assertTrue(await self.relay.deliver("chat", "", chat=True))
        self.assertEqual(self.relay.chat_room(), 0)
        self.assertEqual(await self.relay.deliver("one more", "", chat=True), 0, "A 21st chat message is refused.")
        self.assertEqual(self.relay.problem, "", "Not a problem with the phone: chat waits, requests don't.")
        approval = self.propose_contractor()
        await self.relay.sync()
        self.assertIn(approval["id"], self.relay.records, "A request still goes, from the reserve.")
        await self.receive(self.text("are you there?"))
        self.assertEqual(self.converse.heard, [], "No room for a reply: the text isn't read.")
        self.assertIn("keeping room for requests and questions", self.sent()[-1])
        await self.receive(self.text("hello?"))
        self.assertIn("keeping room", self.sent()[-1])
        self.assertEqual(sum("keeping room" in text for text in self.sent()), 1, "Said once an hour.")

    async def test_a_queued_text_is_not_answered_into_no_room(self):
        # Three quick texts pass the room check together; the first reply uses the hour's last chat room. The other
        # two are not paid for and then dropped: the user is told why instead.
        self.converse = Stub(slow=True)
        self.texting.converse = self.converse
        self.pair()
        for _ in range(MAX_PER_HOUR - RESERVE - 1):
            self.assertTrue(await self.relay.deliver("chat", "", chat=True))
        self.start_worker()
        await self.receive(self.text("one"), self.text("two"), self.text("three"))
        await asyncio.wait_for(self.converse.started.wait(), 2)
        self.converse.release.set()
        await until(lambda: any("keeping room" in text for text in self.sent()))
        self.assertEqual(self.converse.heard, ["one"], "No turn without room for its reply.")
        self.assertTrue(any(text.startswith("You said: one") for text in self.sent()))

    async def test_queue_backlog_and_hourly_limits(self):
        self.converse = Stub(slow=True)
        self.texting.converse = self.converse
        self.pair()
        self.start_worker()
        await self.receive(self.text("one"))
        await asyncio.wait_for(self.converse.started.wait(), 2)
        await self.receive(self.text("two"), self.text("three"))
        self.assertEqual(self.texting.waiting, 3)
        await self.receive(self.text("four"))
        self.assertEqual(self.sent()[-1], "I'm still working through your earlier messages; send that again in a "
                                          "minute.")
        # Sent while the server was off: dropped unread, with one line for the lot.
        await self.receive(message(CHAT, USER, "old one", date=int(self.clock.now) - 700),
                           message(CHAT, USER, "old two", date=int(self.clock.now) - 650))
        self.assertEqual(sum("I was offline" in text for text in self.sent()), 1)
        self.converse.release.set()
        await until(lambda: self.texting.waiting == 0)
        self.assertEqual(self.converse.heard, ["one", "two", "three"])
        # The 21st text in an hour isn't read.
        self.texting.read_at.extend([self.clock.now] * (phone_chat.MAX_TEXTS_PER_HOUR - 3))
        await self.receive(self.text("twenty-one"))
        self.assertIn("That's a lot of messages this hour", self.sent()[-1])
        self.assertNotIn("twenty-one", self.converse.heard)
        self.clock.now += 3601
        await self.receive(self.text("an hour later"))
        await until(lambda: "an hour later" in self.converse.heard)

    async def test_a_world_turn_in_progress_is_waited_for(self):
        self.pair()
        self.busy = True
        self.start_worker()
        with mock.patch.object(phone_chat, "FREE_WAIT", 0.6):
            await self.receive(self.text("first"))
            await until(lambda: self.sent())
            self.assertEqual(self.sent(), [phone_chat.BUSY])
            self.assertEqual(self.converse.heard, [])
            await self.receive(self.text("second"))
            await asyncio.sleep(0.2)
            self.busy = False
            await until(lambda: len(self.sent()) == 2)
        self.assertEqual(self.converse.heard, ["second"])

    async def test_help_and_pair_and_the_daily_cap(self):
        self.pair()
        await self.receive(self.text("/help"))
        self.assertIn("I can get work done by the agents who report to me", self.sent()[-1])
        self.assertIn("today's limit is $3.00", self.sent()[-1])
        await self.receive(self.text("/pair ABC-DEF"))
        self.assertIn("already paired", self.sent()[-1])
        oversight.record("phone_chat", 3.5, model="test", ref="phone")
        await self.receive(self.text("still there?"))
        self.assertIn("I've used today's budget for texting ($3.00)", self.sent()[-1])
        oversight.set_caps({"phone_chat": 0})
        await self.receive(self.text("hello?"))
        self.assertIn("Texting me here is off", self.sent()[-1])
        self.assertFalse(self.relay.snapshot()["texting"]["on"])
        self.assertEqual(self.converse.heard, [])

    async def test_unpairing_drops_queued_texts_and_ends_the_window(self):
        self.pair()
        await self.receive(self.text("one"), self.text("two"))
        self.assertEqual(self.texting.waiting, 2)
        await self.relay.unpair()
        self.assertEqual(self.texting.waiting, 0)
        self.assertFalse(self.relay.phone_active())

    async def test_a_reply_never_reaches_a_chat_paired_after_the_text(self):
        self.converse = Stub(slow=True)
        self.texting.converse = self.converse
        self.pair()
        self.start_worker()
        await self.receive(self.text("what's on today?"))
        await asyncio.wait_for(self.converse.started.wait(), 2)
        await self.relay.unpair()
        self.pair()  # the same phone or another: the answer to the old chat's text isn't sent into it
        self.converse.release.set()
        await until(lambda: self.texting.waiting == 0)
        self.assertFalse(any(text.startswith("You said") for text in self.sent()), self.sent())

    async def test_without_the_part_the_relay_says_texting_is_off(self):
        relay = self.make_relay(transport=self.fake)
        relay.chat = self.relay.chat = {"id": CHAT, "user": USER, "name": "Owner", "paired_at": "x"}
        self.fake.push(self.text("hello"))
        await relay.poll_once(0)
        self.assertIn("Texting me is off here; turn it on in About → Genesis.", self.sent()[-1])


class ChunkTests(unittest.TestCase):
    def test_long_replies_are_split_on_lines_and_cut_safely(self):
        lines = [f"Line {n}: " + "&" * 100 for n in range(200)]
        parts = chunks("\n".join(lines), 10)
        self.assertEqual(len(parts), MAX_CHUNKS)
        self.assertTrue(all(len(part) <= CHUNK + len(MORE) + 1 for part in parts))
        self.assertTrue(parts[-1].endswith(MORE))
        self.assertTrue(parts[0].startswith("Line 0: &amp;"))
        self.assertTrue(all(not part.split("\n")[0].startswith("amp;") for part in parts), "never inside an escape")
        one = chunks("x" * 5000 + " https://evil.example/" + "y" * 10, 4)
        self.assertEqual(len(one), 2)
        self.assertEqual("".join(one).count("<code>"), "".join(one).count("</code>"))
        self.assertEqual(chunks("short", 0), [])
        self.assertEqual(chunks("a\nb", 2), ["a\nb"])


class ServerTextingTests(unittest.IsolatedAsyncioTestCase):
    """The server's side: Sidecar.converse_from_phone with the offline agent, a stand-in Telegram, and the relay."""

    async def asyncSetUp(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        self.sidecar = Sidecar("secret", fake=True)
        support.ask_first(self.sidecar.charter, "builder", "world.change")  # what Genesis files from a text waits
        self.addAsyncCleanup(self.close)
        self.fake = FakeTelegram()
        relay = self.sidecar.relay
        relay.transport, relay.bot = self.fake, Bot(self.fake)
        relay.chat = {"id": CHAT, "user": USER, "name": "Owner", "paired_at": "2026-09-30T10:00:00+00:00"}
        self.clock = Clock()
        relay.clock = self.sidecar.texting.clock = self.clock
        relay.last_input = self.clock.now
        self.broadcasts = []
        original = self.sidecar.broadcast

        async def broadcast(payload):
            self.broadcasts.append(json.loads(json.dumps(payload)))
            await original(payload)

        self.sidecar.broadcast = broadcast
        self.worker = asyncio.create_task(self.sidecar.texting.run())

    async def close(self):
        self.worker.cancel()
        await asyncio.gather(self.worker, return_exceptions=True)
        self.sidecar.heartbeat.cancel()
        await asyncio.gather(self.sidecar.heartbeat, return_exceptions=True)

    async def text(self, words):
        self.fake.push(message(CHAT, USER, words, date=int(self.clock.now)))
        await self.sidecar.relay.poll_once(0)

    def sent(self):
        return [params["text"] for params in self.fake.sent("sendMessage")]

    def starts(self):
        return [a for a in self.sidecar.charter.approvals() if a["kind"] == "task.start"]

    async def test_a_text_is_a_genesis_turn_seen_in_the_world_and_counted(self):
        await self.text("how is everyone?")
        await until(lambda: self.sent())
        self.assertEqual(self.sent(), ["[offline test model] Genesis heard: how is everyone?"])
        histories = [b for b in self.broadcasts if b["type"] == "history"]
        self.assertEqual([h["busy"] for h in histories], [True, False])
        self.assertEqual(histories[-1]["contractor_id"], "genesis")
        self.assertEqual(histories[-1]["messages"][-1]["text"], "[offline test model] Genesis heard: how is everyone?")
        self.assertTrue(any(b["type"] == "genesis" for b in self.broadcasts))
        [line] = (json.loads(raw) for raw in (oversight.agora_home() / oversight.CALLS).read_text().splitlines())
        self.assertEqual((line["purpose"], line["ref"]), ("phone_chat", "phone"))
        self.assertEqual(self.sidecar.busy, set())

    async def test_ask_builder_from_a_text_inside_quiet_hours_reaches_the_phone(self):
        relay = self.sidecar.relay
        relay.change_settings({"quiet_hours": {"start": "22:00", "end": "07:00"}})
        self.clock.now = datetime(2027, 1, 15, 23, 30).timestamp()
        relay.worlds_changed(1)
        relay.presence(5)  # a world is open and was used seconds ago
        self.assertTrue(relay.quiet())
        await self.text("ask builder: tidy the docs folder")
        await until(lambda: self.sent())
        [start] = self.starts()
        self.assertEqual((start["status"], start["payload"]["asked_by"]), ("pending", "genesis"))
        await relay.sync()
        self.assertIn(start["id"], relay.records, "Texting: the request reaches the phone, quiet hours or not.")
        self.assertIn("<b>Genesis asked Mason to start work for you:</b> tidy the docs folder", self.sent()[-1])
        # Without the window (the user went back to the world, then left it), quiet hours hold a notice.
        self.clock.now += 60
        relay.presence(0)
        relay.worlds_changed(0)
        self.assertEqual(relay.notify("correspondent", "A newsletter", ""), "held")

    async def test_a_request_genesis_files_from_a_text_is_approved_by_its_button(self):
        # The user's case on 2026-10-01: a world open and used a moment ago, a text asking Genesis to have Builder do
        # something, then Approve pressed on the phone.
        relay = self.sidecar.relay
        relay.worlds_changed(1)
        relay.presence(5)
        started = []

        async def start(contractor, payload, approval_id, **_):  # no run, so no git worktree is made anywhere
            started.append(approval_id)

        self.sidecar.tasks.start = start
        await self.text("ask builder: tidy the docs folder")
        await until(lambda: self.sent())
        [request] = self.starts()
        await relay.sync()
        sent = next(params for params in self.fake.sent("sendMessage") if "asked Mason" in params["text"])
        approve = sent["reply_markup"]["inline_keyboard"][0][0]["callback_data"]
        self.fake.push(press(CHAT, USER, relay.records[request["id"]]["message_id"], approve, "go"))
        await relay.poll_once(0)
        decided = next(a for a in self.sidecar.charter.approvals() if a["id"] == request["id"])
        self.assertEqual((decided["status"], decided["decided_by"]), ("approved", "you (phone)"))
        self.assertEqual(self.fake.sent("answerCallbackQuery")[-1]["text"], "Done.")
        await until(lambda: started)
        self.assertEqual(started, [request["id"]])

    async def test_text_never_approves_and_a_restart_waits(self):
        await self.text("ask builder: tidy the docs folder")
        await until(lambda: self.sent())
        await self.text("approve it")
        await until(lambda: len(self.sent()) == 2)
        self.assertEqual([a["status"] for a in self.starts()], ["pending"])
        self.sidecar.texting.answering = True
        self.assertIn("your texts to Genesis", self.sidecar.life.busy())
        self.sidecar.texting.answering = False
        self.sidecar.life.restart = {"state": "now"}
        self.assertEqual(await self.sidecar.converse_from_phone("hi"),
                         "Hyprtown is restarting; send that again in a minute.")

    async def test_a_world_turn_that_wins_the_race_is_not_shown_as_finished(self):
        self.sidecar.busy.add("genesis")  # Genesis started answering in the world just before the phone turn
        self.assertEqual(await self.sidecar.converse_from_phone("hi"), "Genesis is still answering")
        histories = [b for b in self.broadcasts if b["type"] == "history"]
        self.assertEqual([h["busy"] for h in histories], [True, True], "Genesis is still busy in the world.")
        self.assertFalse((oversight.agora_home() / oversight.CALLS).exists(), "No turn ran, so none is counted.")

    async def test_over_the_cap_no_turn_runs(self):
        oversight.record("phone_chat", 3.0)
        self.assertIn("I've used today's budget", await self.sidecar.converse_from_phone("hi"))
        self.assertEqual(ContractorStore("genesis").load_messages(), [])


class PhoneTurnShapeTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        self.charter = Charter()
        self.genesis = self.charter.get("genesis")

    async def test_a_phone_turn_is_bounded_and_its_context_says_so(self):
        agent = ClaudeAgent(self.charter)
        agent.client = ScriptedClient(api_message([{"type": "text", "text": "Fine."}], "end_turn"),
                                      api_message([{"type": "text", "text": "Fine."}], "end_turn"))

        async def emit(_):
            pass

        await agent.turn(self.genesis, ContractorStore("genesis"), "hi", emit, channel="phone")
        await agent.turn(self.genesis, ContractorStore("genesis"), "hi", emit)
        phone, world = agent.client.requests
        self.assertEqual((phone["max_tokens"], world["max_tokens"]), (16000, 64000))
        phone_context = phone["messages"][-1]["content"]
        self.assertIn("The user is writing from their phone (Telegram)", phone_context)
        self.assertIn("answered only on that question's own message", phone_context,
                      "Genesis can't pass a texted answer to a task's question on, and is told so.")
        self.assertIn("pass their words to it with answer_job", phone_context, "A job's question it can (231).")
        self.assertIn("Answer first", phone_context)
        self.assertNotIn("writing from their phone", world["messages"][-1]["content"])
        self.assertEqual(phone["system"], world["system"], "The frozen prompt never changes with the channel.")
        self.assertNotIn("phone (Telegram)", json.dumps(system_blocks(self.genesis, self.charter)))
        self.assertNotIn("writing from their phone",
                         context_message(self.genesis, self.charter, ContractorStore("genesis")))

    async def test_every_call_of_a_phone_turn_is_checked_against_the_cap(self):
        remember = {"type": "tool_use", "id": "toolu_1", "name": "remember", "input": {"note": "Likes amber light."}}
        texts = []

        async def emit(event):
            if event["type"] == "delta":
                texts.append(event["text"])

        oversight.record("phone_chat", 3.0, model="test", ref="phone")  # the cap was reached during this turn's call
        agent = ClaudeAgent(self.charter)
        agent.client = ScriptedClient(api_message([remember], "tool_use"),
                                      api_message([{"type": "text", "text": "Saved."}], "end_turn"))
        store = ContractorStore("genesis")
        self.assertEqual(await agent.turn(self.genesis, store, "remember amber", emit, channel="phone"), "budget")
        self.assertEqual(len(agent.client.requests), 1, "No second call once the day's texting budget is used.")
        self.assertEqual(texts[-1], PHONE_CAP_STOP)
        self.assertEqual(store.load_messages()[-1]["content"][0]["type"], "tool_result", "The call kept its result.")
        self.assertEqual(store.notes(), ["Likes amber light."])
        # The world's chat has no such cap: the same turn there makes both calls.
        agent.client = ScriptedClient(api_message([remember], "tool_use"),
                                      api_message([{"type": "text", "text": "Saved."}], "end_turn"))
        self.assertEqual(await agent.turn(self.genesis, store, "remember amber", emit), "end_turn")
        self.assertEqual(len(agent.client.requests), 2)
        # What this turn spent so far counts too.
        oversight.set_caps({"phone_chat": 5.0})
        self.assertTrue(phone_budget_left(1.9))
        self.assertFalse(phone_budget_left(2.0))
        oversight.set_caps({"phone_chat": 0})
        self.assertFalse(phone_budget_left(0.0))

    async def test_the_request_is_well_formed_until_the_network(self):
        agent = ClaudeAgent(self.charter)
        agent.client = anthropic.AsyncAnthropic(api_key="test", base_url="http://127.0.0.1:9", max_retries=0)

        async def emit(_):
            pass

        with self.assertRaises(anthropic.APIConnectionError):
            await agent.turn(self.genesis, ContractorStore("genesis"), "hello", emit, channel="phone")


if __name__ == "__main__":
    unittest.main()
