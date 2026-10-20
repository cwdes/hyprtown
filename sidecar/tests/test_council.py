"""The owner's council (council.py, DECISIONS 189, 192): a session the owner starts convenes at the table, sends members
to read the web (read-only, findings checked against the pages read), holds side conversations at the same time in
their own places, reconvenes to report and debate, and ends in a synthesis with its sources that each member checks;
the owner's words direct it at any time; "wrap up" too early says what's missing and waits; caps end it cleanly with
an outcome; members hold nothing; "Do it" after reading files as after reading. No network and no model: the offline
agent, the offline web, or a scripted model; every test has its own AGORA_HOME."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import tempfile
import unittest

os.environ.setdefault("AGORA_HOME", tempfile.gettempdir())  # replaced per test, before anything reads it
os.environ["AGORA_COUNCIL_PACE"] = "0"
os.environ["AGORA_COUNCIL_WALK"] = "0"

from agora_sidecar.agent import FakeAgent, run_tool_async
from agora_sidecar.charter import Charter
from agora_sidecar.store import ContractorStore
from agora_sidecar.council import (CONVENE, DO_IT, RESEARCH, RESEARCH_TOOLS, AfterReading, Council, CouncilError,
                                   CouncilLine, catalogue, member_system)
from agora_sidecar.voice import address
from agora_sidecar.webread import FakeWeb

QUESTION = "Which open-source projects should the agents help maintain?"
PAGE = "https://sample.invalid/ai/agent-framework-1-0"


class Scripted:
    """A paid model stand-in: every call costs `usd`. A research call searches, reads one sample page and reports a
    finding on it (and one on a page it never read); a member named in `dissent` dissents when it checks."""

    def __init__(self, usd=0.01, dissent=""):
        self.usd, self.dissent, self.calls = usd, dissent, []

    async def complete(self, **kw):
        self.calls.append(kw)
        paid = {"usd": self.usd, "model": "claude-sonnet-5-5", "stop_reason": "end_turn", "usage": {}}
        if kw.get("tools"):
            step = sum(1 for m in kw["messages"] if m["role"] == "assistant")
            use = [{"id": "t1", "name": "search_web", "input": {"query": "agent framework", "source": "news"}},
                   {"id": "t2", "name": "read_page", "input": {"url": PAGE}},
                   {"id": "t3", "name": "report_findings", "input": {"summary": "It's stable now [E1].", "findings": [
                       {"claim": "The framework reached 1.0.", "url": PAGE,
                        "quote": "An open-source framework for building software agents reached version 1.0."},
                       {"claim": "Made up.", "url": "https://example.com/never-read", "quote": "nothing"}]}}][min(step, 2)]
            return {**paid, "text": "", "content": [{"type": "tool_use", **use}], "tool_uses": [use]}
        return {**paid, "text": f"My view, number {len(self.calls)}.", "content": [], "tool_uses": []}

    async def one_shot(self, system, prompt, **kw):
        text = kw["offline"]
        if self.dissent and "Does it state your view fairly" in prompt and f"You are {self.dissent}." in system:
            text = json.dumps({"stance": "dissent", "line": "No: I hold the opposite."})
        return {"text": text, "usd": self.usd, "model": kw.get("model") or "claude-haiku-5-5",
                "stop_reason": "end_turn", "usage": {}}


class Base(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        self.charter = Charter()
        self.genesis = self.charter.get("genesis")
        self.told: list[dict] = []
        self.hook = None

    async def broadcast(self, payload):
        self.told.append(payload)
        if self.hook is not None:
            self.hook(payload)

    def council(self, agent=None, fake=True):
        return Council(self.charter, agent or FakeAgent(self.charter), self.broadcast, fake=fake, web=FakeWeb())

    async def sit(self, council, **kw):
        record = await council.start(QUESTION, **kw)
        await council.tasks[record["id"]]
        return record

    def said(self, record, *kinds):
        return [(t["from"], t["kind"], t["place"]) for t in record["transcript"] if not kinds or t["kind"] in kinds]


class SessionTests(Base):
    async def test_convene_research_breakouts_reconvene_to_a_sourced_checked_thesis(self):
        council = self.council()
        places = []
        self.hook = lambda p: places.append({m: w["place"] for m, w in p["sessions"][0]["where"].items()}) \
            if p["type"] == "council" and p["sessions"] and p["sessions"][0]["status"] == "in_session" else None
        record = await self.sit(council)
        members = record["members"]
        said = self.said(record)
        self.assertEqual(said[0], ("owner", "question", "table"))  # the owner's question, said at the table
        self.assertEqual(said[1:6], [(m, "opening", "table") for m in members])
        # Research: the chair sends members to the reading spot; findings checked against the pages read.
        readers = [t for t in record["research"] if t["state"] == "done"]
        self.assertTrue(2 <= len(readers) <= 3)
        self.assertTrue(record["evidence"] and all(e["url"].startswith("https://sample.invalid/") and e["quoted"]
                                                   for e in record["evidence"]))
        self.assertTrue(any(k == "findings" and p == "reading" for _, k, p in said))
        self.assertTrue(any(set(p.values()) & {"reading"} for p in places))  # the readers were at the reading spot
        # Side conversations: groups of two or three, each in its own place, every member in one.
        groups = record["groups"]
        self.assertEqual(sorted(m for g in groups for m in g["members"]), sorted(members))
        self.assertTrue(all(2 <= len(g["members"]) <= 3 and g["turns"] >= 2 for g in groups))
        for group in groups:
            here = [w for w, k, p in said if p == group["id"]]
            self.assertTrue(here and set(here) <= set(group["members"]))
        # Reconvened: each group reports at the table, then challenges and rebuttals.
        kinds = [k for _, k, p in said if p == "table"]
        self.assertEqual(kinds.count("report"), len(groups))
        self.assertLess(kinds.index("report"), kinds.index("challenge"))
        self.assertEqual(sorted(w for w, k, _ in said if k == "rebuttal"), sorted(members))
        outcome = record["outcome"]
        self.assertEqual((record["status"], outcome["type"], outcome["provisional"]), ("closed", "thesis", False))
        self.assertTrue(outcome["evidence"][0]["sources"][0]["url"].startswith("https://sample.invalid/"))
        self.assertTrue(outcome["tainted"] and council.after_reading(record))
        self.assertEqual([c["member"] for c in outcome["checks"]], members)
        lines = [p for p in self.told if p["type"] == "council_line"]
        self.assertEqual([p["n"] for p in lines], list(range(1, len(record["transcript"]) + 1)))

    async def test_after_reading_members_open_only_addresses_read_or_the_owners(self):
        """The link-origin guard (DECISIONS 224) in the council's research: the session's results and pages, and the
        owner's words; never an address a member wrote."""
        council = self.council()
        record = {"id": "cnc_links", "question": "Is https://owner.example/pricing worth it?", "asked": {},
                  "transcript": [{"from": "owner", "text": "also see https://owner.example/terms."}]}
        council._heard(record, [PAGE], "Address: https://sample.invalid/ai/other.", "agent framework")
        for url in (PAGE, "https://sample.invalid/ai/other", "https://owner.example/pricing",
                    "https://owner.example/terms"):
            self.assertEqual(council._may_open(record, url), "", url)
        self.assertIn("Not opened", council._may_open(record, PAGE + "?q=the-question"))

    async def test_members_hold_nothing_but_read_only_research_and_know_each_other(self):
        agent = Scripted()
        council = self.council(agent, fake=False)
        record = await self.sit(council, members=["plato", "nietzsche", "grant"])
        speeches = [c for c in agent.calls if not c.get("tools")]
        research = [c for c in agent.calls if c.get("tools")]
        self.assertTrue(speeches and research)
        self.assertEqual({t["name"] for c in research for t in c["tools"]},
                         {t["name"] for t in RESEARCH_TOOLS})  # search, read, report: nothing that acts
        self.assertTrue(all(c["effort"] == "high" for c in research))
        # The finding on the page it read is evidence with its source; the one on a page it never read is dropped.
        self.assertEqual([e["url"] for e in record["evidence"]], [PAGE] * len(record["research"]))
        self.assertTrue(all(t["dropped"] == 1 for t in record["research"]))
        seated = [m for m in catalogue() if m["id"] in ("plato", "nietzsche", "grant")]
        brief = member_system(next(m for m in seated if m["id"] == "nietzsche"), seated)
        self.assertIn("You are Nietzsche.", brief)
        self.assertIn("Plato: wrote the Symposium", brief)
        self.assertNotIn("With Rockefeller:", brief)
        # Without council.research, nobody reads and the chair says so.
        self.genesis.grants[RESEARCH] = "ask"
        again = await self.sit(self.council(Scripted(), fake=False))
        self.assertEqual((again["research"], again["evidence"], again["research_allowed"]), ([], [], False))
        self.assertTrue(any("can't read the web" in t["text"] for t in again["transcript"] if t["from"] == "chair"))


class ChatTests(Base):
    """One-on-one talk with a member in the hall (council_chat.py, DECISIONS 195)."""

    async def test_a_reply_is_one_call_without_tools_recorded_with_its_cost(self):
        agent = Scripted(usd=0.011)
        council = self.council(agent, fake=False)
        said = await council.chat.reply("grant", "What would you do on Monday?")
        self.assertEqual((said["member"], said["name"], said["text"]), ("grant", "Grant", "My view, number 1."))
        self.assertEqual(len(agent.calls), 1)
        call = agent.calls[0]
        self.assertFalse(call.get("tools"))
        self.assertEqual(call["effort"], "low")
        self.assertIn("You are Grant.", call["system"])
        self.assertIn("talking with you alone", call["system"])
        self.assertNotIn("<the_others>\n- Plato", call["system"])  # nobody else's card: it is alone
        self.assertEqual(call["messages"], [{"role": "user", "content": "What would you do on Monday?"}])
        # Recorded in the home, never git, and counted: today's spend and replies, the day's turns handed back.
        record = json.loads((council.folder / "chat_grant.json").read_text())
        self.assertEqual([t["role"] for t in record["turns"]], ["owner", "member"])
        self.assertEqual((said["spent_today"], said["replies_today"]), (0.011, 1))
        again = await council.chat.reply("grant", "And after that?")
        self.assertEqual(len(agent.calls[1]["messages"]), 3)
        self.assertEqual(again["replies_today"], 2)
        self.assertEqual(council.snapshot()["chat"]["replies_today"], 2)
        # Unknown members and empty words are refused before any call.
        with self.assertRaises(CouncilError):
            await council.chat.reply("nobody", "hello")
        with self.assertRaises(CouncilError):
            await council.chat.reply("grant", "")
        self.assertEqual(len(agent.calls), 2)

    async def test_the_chats_own_caps_stop_it_and_a_seated_member_is_not_talked_to_alone(self):
        agent = Scripted(usd=0.2)
        council = self.council(agent, fake=False)
        council.set_caps({"chat_usd": 0.5, "chat_replies": 3})
        self.assertEqual(council.caps()["chat_usd"], 0.5)
        await council.chat.reply("plato", "Define the good.")
        await council.chat.reply("plato", "Go on.")
        with self.assertRaises(CouncilError) as refused:  # the third would pass $0.50
            await council.chat.reply("plato", "And?")
        self.assertIn("budget", str(refused.exception))
        self.assertEqual(len(agent.calls), 2)
        council.set_caps({"chat_usd": 5.0})
        await council.chat.reply("plato", "And?")
        with self.assertRaises(CouncilError) as refused:  # the fourth passes 3 replies
            await council.chat.reply("plato", "More.")
        self.assertIn("replies", str(refused.exception))
        self.assertEqual(len(agent.calls), 3)
        # Off on the Permissions page: no call at all.
        council.set_caps({"chat_usd": 0.0, "chat_replies": 100})
        with self.assertRaises(CouncilError):
            await council.chat.reply("grant", "Hello.")
        # A member sitting in a session can't be talked to alone until it ends.
        council.set_caps({"chat_usd": 5.0})
        council = self.council()
        record = await council.start(QUESTION, members=["plato", "grant"])
        with self.assertRaises(CouncilError) as refused:
            await council.chat.reply("grant", "Psst.")
        self.assertIn("at the table", str(refused.exception))
        await council.tasks[record["id"]]
        said = await council.chat.reply("grant", "Now?")
        self.assertIn("[offline test model] Grant, to you alone", said["text"])


class OwnerTests(Base):
    async def test_wrap_up_too_early_says_whats_missing_and_waits_then_continue_or_anyway(self):
        council = self.council()
        state = {}

        def hook(payload):
            if payload["type"] != "council_line":
                return
            if payload["n"] == 2 and "wrapped" not in state:
                state["wrapped"] = council.interject(payload["id"], "wrap up")
            if payload["from"] == "chair" and "Before I wrap up" in payload["text"] and "go" not in state:
                state["go"] = council.interject(payload["id"], "continue")
        self.hook = hook
        record = await self.sit(council)
        chair = next(t["text"] for t in record["transcript"] if "Before I wrap up" in t["text"])
        self.assertIn("nobody has looked anything up yet", chair)
        self.assertIn("side conversations haven't been held", chair)
        self.assertEqual(record["outcome"]["provisional"], False)  # it went on and finished
        self.assertTrue(record["groups"] and record["evidence"])
        # "Wrap up anyway": a provisional outcome that names what's missing.
        council = self.council()
        self.hook = lambda p: (council.interject(p["id"], "wrap up"), council.interject(p["id"], "wrap up anyway")) \
            if p["type"] == "council_line" and p["n"] == 2 else None
        record = await self.sit(council)
        self.assertEqual(record["stop_reason"], "owner")
        self.assertTrue(record["outcome"]["provisional"])
        self.assertTrue(any("looked anything up" in m for m in record["outcome"]["missing"]))

    async def test_directions_research_move_ask_in_a_group_and_reconvene(self):
        council = self.council()
        state = {}

        def hook(payload):
            if payload["type"] != "council_line" or not payload.get("place", "").startswith("g"):
                return
            record = council.get(payload["id"])
            if "sent" not in state:
                g1, g2 = record["groups"][0], record["groups"][1]
                state["mover"], state["to"] = g1["members"][0], g2["members"][0]
                state["sent"] = council.interject(payload["id"], f"send {record['names'][g2['members'][1]]} to "
                                                                 "research how long maintainers take per review")
                council.interject(payload["id"], f"move {record['names'][state['mover']]} to "
                                                 f"{record['names'][state['to']]}'s group")
                council.interject(payload["id"], f"{record['names'][g1['members'][1]]}, what would you do first?",
                                  group=g1["id"])
            elif "back" not in state and any(t["kind"] == "answer" for t in record["transcript"]):
                state["back"] = council.interject(payload["id"], "reconvene now")
        self.hook = hook
        record = await self.sit(council)
        owner = [t for t in record["transcript"] if t["from"] == "owner"]
        self.assertEqual([t["kind"] for t in owner[1:]], ["research", "move", "ask_member", "reconvene"])
        asked = next(t for t in record["transcript"] if t["kind"] == "answer")
        self.assertEqual(asked["place"], "g1")  # answered where it stood, in its side conversation
        self.assertTrue(any(t["by"] == "owner" and "maintainers" in t["question"] for t in record["research"]))
        moved = next(g for g in record["groups"] if state["to"] in g["members"])
        self.assertIn(state["mover"], moved["members"])
        self.assertTrue(any(t["kind"] == "report" for t in record["transcript"]))  # reconvened, reported

    async def test_genesis_convenes_only_on_the_owners_words_and_passes_directions(self):
        council = self.council()
        self.assertIsNone(await council.by_words(self.genesis, "What's on today?", "world"))
        reply = await council.by_words(self.genesis, "Convene the council on whether I should take the job in Oslo",
                                       "phone")
        self.assertIn("convened", reply)
        live = council.live
        self.assertEqual((live["question"], live["asked"]["via"]), ("whether I should take the job in Oslo", "phone"))
        self.assertIn("will hear you", await council.by_words(self.genesis, "Council, simplicity matters most.", "voice"))
        self.assertIn("will hear you", await council.by_words(self.genesis, "send Grant to research Oslo rents", "phone"))
        self.assertIsNone(await council.by_words(self.genesis, "What's the weather?", "world"))
        self.assertIn("already sitting", await council.by_words(self.genesis, "Convene the council on something else",
                                                                "world"))
        await council.tasks[live["id"]]
        self.assertEqual([t["kind"] for t in live["transcript"] if t["from"] == "owner"][1:], ["constraint", "research"])
        self.genesis.grants[CONVENE] = "ask"
        self.assertIn("charter doesn't let me", await council.by_words(self.genesis, "Convene the council on a question",
                                                                       "world"))

    async def test_genesis_convenes_from_natural_words_only_on_the_owners_own_turn(self):
        council, agent, events = self.council(), FakeAgent(self.charter), []
        agent.council = council

        async def emit(event):
            events.append(event)
        words = ("I'd like the council to deliberate on ways to keep a small open-source project healthy for years, "
                 "like rotating maintainers or a slower release cycle.")
        self.assertIsNone(await council.by_words(self.genesis, words, "world"), "the rule doesn't match it")
        # After reading (a council outcome's action, or any turn that read other people's words): refused.
        await agent.turn(self.genesis, ContractorStore("genesis"), words, emit, after_reading=True)
        self.assertIsNone(council.live)
        self.assertIn("Not done:", "".join(e.get("text", "") for e in events))
        # "Do it"'s line, a paraphrase, or no owner's words in the turn: refused by the council too.
        turn = {"channel": "world", "words": DO_IT + "x”, I'd like this done: debate whether to rotate maintainers"}
        for args, turn in (({"question": "whether to rotate maintainers"}, turn),
                           ({"question": "What should the owner build next?"}, {"words": words}),
                           ({"question": "ways to keep a project healthy"}, {"words": ""})):
            result = await run_tool_async(self.genesis, self.charter, ContractorStore("genesis"), "council_convene",
                                          args, turn=turn, council=council)
            self.assertTrue(result.is_error, args)
        self.assertIsNone(council.live)
        # The owner's own message: a session on their words, the message kept verbatim beside the question.
        await agent.turn(self.genesis, ContractorStore("genesis"), words, emit, channel="voice")
        live = council.live
        self.assertEqual(live["question"], "ways to keep a small open-source project healthy for years, like rotating "
                                           "maintainers or a slower release cycle")
        self.assertEqual(live["asked"], {**live["asked"], "words": words, "via": "voice", "question_by": "genesis"})
        await council.tasks[live["id"]]

    async def test_genesis_context_carries_the_council_line(self):
        council = self.council()
        self.assertIn("not sitting; web research is on", council.context_line(self.genesis))
        self.assertEqual(council.context_line(self.charter.get("builder")), "", "only for whoever convenes it")
        record = await council.start(QUESTION)
        line = council.context_line(self.genesis)
        for part in ("sitting now", QUESTION, "Contrarian", "minutes left", "web research is on"):
            self.assertIn(part, line)
        await council.tasks[record["id"]]
        line = council.context_line(self.genesis)
        self.assertIn("it's on the Council page. Its members read the web", line, "a session that read the web: no words")
        self.assertNotIn(record["outcome"]["thesis"][:40], line)
        self.assertIn("read_out what=council", line, "and the way to read it back is named (DECISIONS 197)")
        record["tainted"], record["evidence"] = False, []
        self.assertIn(record["outcome"]["thesis"][:40], council.context_line(self.genesis))
        self.genesis.grants.pop(RESEARCH)
        self.assertIn("web research is off", council.context_line(self.genesis))

    async def test_words_to_nobody_in_the_hall_reach_genesis_while_no_session_sits(self):
        council = self.council()
        self.assertEqual((council.hears_in("council_hall"), council.hears_in("lodge"), council.hears_in("")),
                         ("genesis", "", ""))
        names = {"genesis": ["Genesis"], "builder": ["Mason"]}
        self.assertEqual(address.resolve("can the council weigh in on this", names, room="genesis"),
                         address.Addressed("genesis", "room"))
        self.assertEqual(address.resolve("can the council weigh in", names, facing="builder", room="genesis").to,
                         "builder", "who you face still comes first")
        record = await council.start(QUESTION)
        self.assertEqual(council.hears_in("council_hall"), "", "a sitting council hears its own words")
        await council.tasks[record["id"]]

    async def test_do_it_after_reading_files_as_after_reading(self):
        council = self.council()
        record = await self.sit(council)
        self.assertTrue(council.after_reading(record))
        words = council.request_words(record, record["outcome"]["actions"][0])
        self.assertIsInstance(AfterReading(words), str)
        # A turn that starts after reading can't write the notebook, as one that read mail can't.
        agent, events = FakeAgent(self.charter), []

        async def emit(event):
            events.append(event)
        await agent.turn(self.genesis, ContractorStore("genesis"), "remember the council said so", emit,
                         after_reading=True)
        self.assertIn("Not done:", "".join(e.get("text", "") for e in events))
        council.mark_done(record["id"], 1, "world")
        with self.assertRaises(CouncilError):
            council.action(record["id"], 1)  # once

    async def test_do_it_is_done_only_when_something_was_filed(self):
        # 10-14: "Do 1" was marked done while Genesis answered "That one is yours to answer" (DECISIONS 220).
        council = self.council()
        record = await self.sit(council)
        mine = record["outcome"]["actions"][1]
        self.assertTrue(mine["owner"])
        with self.assertRaisesRegex(CouncilError, "yours to do"):
            council.action(record["id"], 2)
        council.mark_asked(record["id"], 1, "world")
        with self.assertRaisesRegex(CouncilError, "still answering"):
            council.action(record["id"], 1)
        council.answered(record["id"], 1, filed=False)
        self.assertIsNone(record["outcome"]["actions"][0]["done"])
        council.action(record["id"], 1)  # nothing filed: it can be pressed again
        council.mark_asked(record["id"], 1, "phone")
        council.answered(record["id"], 1, filed=True)
        self.assertEqual(record["outcome"]["actions"][0]["done"]["via"], "phone")


class CapTests(Base):
    async def test_a_cap_ends_the_phase_and_still_delivers_and_a_dissent_is_named(self):
        agent = Scripted(usd=0.05, dissent="Nietzsche")
        council = self.council(agent, fake=False)
        council.set_caps({"session_usd": 1.0})
        record = await self.sit(council, members=["plato", "aristotle", "nietzsche", "grant", "rockefeller"])
        self.assertEqual(record["stop_reason"], "cap")
        self.assertLessEqual(council.session_usd(record), 1.0 + 0.05)
        self.assertEqual(record["outcome"]["type"], "thesis")
        self.assertIn("nietzsche", [d["member"] for d in record["outcome"]["dissents"]])

    async def test_too_little_left_gives_the_servers_outcome_from_the_record(self):
        council = self.council(Scripted(usd=0.24), fake=False)
        council.set_caps({"daily_usd": 0.45})
        record = await self.sit(council)
        self.assertEqual((record["outcome"]["type"], record["status"]), ("unfinished", "stopped"))

    async def test_a_restart_pauses_and_the_owner_resumes(self):
        council = self.council()
        record = await council.start(QUESTION)
        await asyncio.sleep(0)
        council.tasks[record["id"]].cancel()
        with self.assertRaises(BaseException):
            await council.tasks[record["id"]]
        again = self.council()  # the server comes back
        self.assertEqual(again.get(record["id"])["status"], "paused")
        again.command(record["id"], "resume")
        await again.tasks[record["id"]]
        self.assertEqual(again.get(record["id"])["status"], "closed")


class PhoneTests(Base):
    async def test_the_outcome_goes_to_the_phone_while_away_and_a_press_works_once(self):
        council = self.council()
        record = await self.sit(council)
        sent, answers, asked = [], [], []

        class Relay:
            fake, chat = True, {"id": 7}

            def can_send(self):
                return True

            def away(self):
                return True

            def hushed(self):
                return False

            async def deliver(self, text, shown, keyboard=None, chat=False):
                sent.append((text, keyboard))
                return 99

            def save(self):
                pass

            def signature(self):
                return "— Genesis"

            async def answer(self, callback_id, text, alert=False):
                answers.append(text)

        async def do(session_id, n):
            council.mark_done(session_id, n, "phone")
            asked.append((session_id, n))
            return "Sent to Genesis as your request."

        line = CouncilLine(Relay(), council, do)
        await line.tick()
        await line.tick()
        self.assertEqual(len(sent), 1)
        text, keyboard = sent[0]
        self.assertIn("written by the model", text)
        self.assertIn("waits for your OK", text)
        press = keyboard[0][0]["callback_data"]
        self.assertTrue(await line.on_press({"message": {"message_id": 99}}, press, "c1"))
        self.assertTrue(await line.on_press({"message": {"message_id": 99}}, press, "c2"))
        self.assertEqual(asked, [(record["id"], 1)])
        self.assertIn("already asked", answers[1])


if __name__ == "__main__":
    unittest.main()
