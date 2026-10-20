"""Genesis' reach (reach.py, DECISIONS 197), from the owner's failed requests of 11 October: the council's thesis reaches
the phone (fitted, never retried for ever, and when convened from the phone), Genesis reads a record back and sends it
word for word, an action asked for after reading becomes a card the owner presses, a job no report can do isn't filed,
a timed check stops a job, and a council question can come from the owner's earlier message. No network, no model."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

os.environ.setdefault("AGORA_HOME", tempfile.gettempdir())  # replaced per test, before anything reads it
os.environ["AGORA_COUNCIL_PACE"] = "0"
os.environ["AGORA_COUNCIL_WALK"] = "0"

from agora_sidecar.agent import FakeAgent, run_tool_async
from agora_sidecar.council import _PRESS, FITS, CouncilLine
from agora_sidecar.reach import ACT, Reach
from agora_sidecar.relay import Relay
from agora_sidecar.store import ContractorStore
from agora_sidecar.telegram import FakeTelegram
from agora_sidecar.watches import Watches
from test_council import QUESTION, Base


class StubRelay:
    fake, chat = True, {"id": 7}

    def __init__(self, away=True, refuse=""):
        self.is_away, self.refuse, self.sent, self.last_refusal = away, refuse, [], ""

    def can_send(self):
        return True

    def away(self):
        return self.is_away

    def hushed(self):
        return False

    async def deliver(self, text, shown, keyboard=None, chat=False):
        self.sent.append((text, keyboard))
        self.last_refusal = self.refuse
        return 0 if self.refuse else 99

    def save(self):
        pass

    def signature(self):
        return "— Genesis"


async def nothing(*_):
    return ""


def swollen(record):
    """The outcome of 11 October was 17 KB: everything at its longest."""
    outcome = record["outcome"]
    outcome["thesis"] = "Thesis words. " * 90
    outcome["evidence"] = [{"text": "Evidence point. " * 25, "sources": [{"site": "example.org"}]} for _ in range(8)]
    outcome["options"] = [{"text": "An option", "numbers": "n", "risks": "r", "sources": []}]
    outcome["dissents"] = [{"member": m, "text": "I dissent. " * 27} for m in record["members"]]
    outcome["actions"] = [{"n": n, "text": f"Action {n} " + "word " * 40, "why": "", "done": None} for n in range(1, 6)]
    return record


class PhoneOutcomeTests(Base):
    async def test_a_long_outcome_fits_telegram_and_its_fifth_button_works(self):
        council = self.council()
        record = swollen(await self.sit(council))
        line = CouncilLine(StubRelay(), council, nothing)
        text = line.text(record)
        self.assertLessEqual(len(text), FITS)
        self.assertIn("send me the thesis", text)
        await line.tick()
        buttons = line.relay.sent[0][1][0]
        self.assertEqual(len(buttons), 5)
        self.assertIsNotNone(_PRESS.fullmatch(buttons[4]["callback_data"]), "Do 5 is a real button")

    async def test_convened_from_the_phone_it_goes_there_and_a_refusal_is_not_retried(self):
        council = self.council()
        from_page = await self.sit(council)
        record = await self.sit(council, via="phone")
        relay = StubRelay(away=False)
        line = CouncilLine(relay, council, nothing)
        await line.tick()
        self.assertEqual(list(line.sent), [record["id"]], "the phone's session goes; the page's waits for away")
        self.assertNotIn(from_page["id"], line.sent)
        refusing = CouncilLine(StubRelay(away=True, refuse="Bad Request: message is too long"), council, nothing)
        await refusing.tick()
        await refusing.tick()
        self.assertEqual(len(refusing.relay.sent), 2, "each outcome tried once, then recorded as refused")
        self.assertTrue(all(sent.get("refused") for sent in refusing.sent.values()))


class ReadBackTests(Base):
    async def test_read_out_then_a_note_becomes_a_card_the_owner_presses(self):
        council = self.council()
        record = await self.sit(council)
        record["tainted"] = True  # its members read the web
        reach = Reach(self.charter, council=council)
        agent = FakeAgent(self.charter)
        agent.reach = reach
        reach.perform = agent.perform
        store = ContractorStore("genesis")
        turn: dict = {"channel": "phone", "words": "read me the thesis and note that I liked it"}
        read = await run_tool_async(self.genesis, self.charter, store, "read_out", {"what": "council"}, turn=turn,
                                    reach_desk=reach)
        self.assertFalse(read.is_error, read.text)
        self.assertIn(record["outcome"]["thesis"][:40], read.text)
        self.assertTrue(turn["mail_read"], "reading back taints the turn")
        note = await run_tool_async(self.genesis, self.charter, store, "remember", {"note": "Liked the thesis."},
                                    turn=turn, reach_desk=reach)
        self.assertFalse(note.is_error, note.text)
        self.assertEqual(store.notes(), [], "nothing written after reading")
        card = next(a for a in self.charter.approvals() if a["kind"] == ACT)
        self.assertIn("Liked the thesis.", card["payload"]["what"])
        self.charter.resolve(card["id"], "approve")
        await asyncio.gather(*reach.tasks)
        self.assertEqual(store.notes(), ["Liked the thesis."], "the owner's press did exactly that")

    async def test_send_me_the_thesis_goes_to_the_phone_word_for_word_with_its_buttons(self):
        council = self.council()
        record = swollen(await self.sit(council))
        fake = FakeTelegram()

        async def publish(_payload):
            pass

        relay = Relay(self.charter, None, False, publish, None, transport=fake)
        relay.chat = {"id": 5551, "user": 5551, "name": "Owner", "paired_at": "2026-10-11T10:00:00+00:00"}
        line = CouncilLine(relay, council, nothing)
        reach = Reach(self.charter, relay=relay, council=council, council_line=line)
        text, failed = await reach.send_to_phone(self.genesis, {"what": "council"})
        self.assertFalse(failed, text)
        sent = [params for method, params, _ in fake.calls if method == "sendMessage"]
        self.assertGreater(len(sent), 1, "the whole outcome, in parts")
        self.assertTrue(all(len(params["text"]) <= 4096 for params in sent))
        self.assertIn("Evidence point.", "".join(params["text"] for params in sent))
        self.assertIn("reply_markup", sent[-1], "the last part carries the Do buttons")
        self.assertIn(record["id"], line.sent)

    async def test_genesis_sends_a_waiting_card_to_the_phone_by_its_id(self):
        """DECISIONS 221: an approval card sent to the phone on request: the relay words it; Genesis names the id."""
        fake = FakeTelegram()

        async def publish(_payload):
            pass

        relay = Relay(self.charter, None, False, publish, None, transport=fake)
        relay.chat = {"id": 5551, "user": 5551, "name": "Owner", "paired_at": "2026-10-11T10:00:00+00:00"}
        self.charter.register("board.extend", lambda _a: None, lambda _a: None)
        card = self.charter.file("board.extend", self.genesis, "More room for “Maps”? It stopped because its runs "
                                 "are used.", {"item_id": "bi_0000aaaa", "why": "its runs are used"})
        reach = Reach(self.charter, relay=relay)
        result = await run_tool_async(self.genesis, self.charter, ContractorStore("genesis"), "send_to_phone",
                                      {"what": "approval", "id": card["id"]}, turn={}, reach_desk=reach)
        self.assertFalse(result.is_error, result.text)
        sent = [params for method, params, _ in fake.calls if method == "sendMessage"]
        self.assertEqual(sent[-1]["reply_markup"]["inline_keyboard"][0][0]["text"], "✓ Give it more room")
        self.assertNotIn("More room for", result.text, "Genesis gets ids and kinds, never the words")

    async def test_no_job_is_filed_for_a_report_that_cant_read_the_council(self):
        result = await run_tool_async(self.genesis, self.charter, ContractorStore("genesis"), "delegate_job", {
            "who": "correspondent", "title": "Brief", "goal": "Mail me a brief of the council's thesis",
            "plan": ["Read the council's thesis"], "deliverable": "A brief"}, turn={}, jobs=object())
        self.assertTrue(result.is_error)
        self.assertIn("read_out", result.text, "the error names what works instead")

    async def test_a_council_question_from_the_owners_earlier_message(self):
        council = self.council()
        turn = {"channel": "phone", "words": "yes, do that",
                "earlier": ["hmm", f"I want the council to think about {QUESTION}"]}
        result = await run_tool_async(self.genesis, self.charter, ContractorStore("genesis"), "council_convene",
                                      {"question": QUESTION}, turn=turn, council=council)
        self.assertFalse(result.is_error, result.text)
        self.assertEqual(council.live["asked"]["words"], turn["earlier"][1])
        council.command(council.live["id"], "stop")
        made_up = await run_tool_async(self.genesis, self.charter, ContractorStore("genesis"), "council_convene",
                                       {"question": "What should I invest in this year to get rich fast?"},
                                       turn=turn, council=self.council())
        self.assertTrue(made_up.is_error, "a question in none of the owner's messages is still refused")


class PictureTests(Base):
    async def test_a_picture_of_a_place_or_the_owners_view_goes_only_where_asked(self):
        from agora_sidecar.eyes import FakeEyes
        relay = StubRelay()
        photos = []

        async def photo_asked(path, caption):
            photos.append((path.read_bytes(), caption))
            return ""

        async def send_asked(texts, shown):
            relay.sent.append((texts, None))
            return len(texts)

        relay.photo_asked, relay.send_asked = photo_asked, send_asked
        sent = []

        async def broadcast(payload):
            sent.append(payload)
            reach.captured({"type": "capture", "id": "not-asked", "jpeg": "/9j/AAAA"})  # no such request: ignored
            reach.captured({"type": "capture", "id": payload["id"], "jpeg": "aGVsbG8="})  # not a JPEG: ignored
            reach.captured({"type": "capture", "id": payload["id"], "jpeg": "/9j/4AAQ"})

        reach = Reach(self.charter, relay=relay, eyes=FakeEyes(), broadcast=broadcast)
        text, failed, _ = await reach.picture(self.genesis, {"place": "my view"})
        self.assertTrue(failed and "isn't open" in text, text)
        reach.worlds = lambda: 1
        text, failed, _ = await reach.picture(self.genesis, {"place": "my view"})
        self.assertFalse(failed, text)
        await asyncio.gather(*reach.tasks)
        self.assertEqual([p["type"] for p in sent], ["capture"])
        self.assertEqual(photos[0][0][:3], b"\xff\xd8\xff")
        text, failed, _ = await reach.picture(self.genesis, {"place": "the council"})
        self.assertTrue(failed and "no real renderer" in text, "no renderer here, said plainly: " + text)
        text, failed, _ = await reach.picture(self.genesis, {"place": "the jetty", "from": "underneath"})
        self.assertTrue(failed and "from is one of" in text, text)
        text, failed, _ = await reach.picture(self.genesis, {"place": "last look"})
        self.assertTrue(failed and "look_at the place first" in text, text)
        self.assertEqual(len(photos), 1, "only the owner's view went")

    async def test_genesis_looks_with_its_own_eyes_and_sends_what_it_saw(self):
        from agora_sidecar.eyes import Look, cameras
        relay = StubRelay()
        photos = []

        async def photo_asked(path, caption):
            photos.append((path.read_bytes(), caption))
            return ""

        relay.photo_asked = photo_asked
        home = Path(os.environ["AGORA_HOME"])
        asked = []

        class Seeing:
            async def look_at_head(self, repo, out, name, views):
                specs = cameras(views)
                asked.append(specs)
                out.mkdir(parents=True, exist_ok=True)
                if "moon" in specs[0]:
                    return Look(places_missing=["the moon"], place_names=["lodge", "lodge front stair", "jetty"])
                image = out / f"{name}_0.jpg"
                image.write_bytes(b"\xff\xd8\xff\xe0 a picture")
                return Look(images=[image], labels=specs, places={0: "lodge front stair"})

        reach = Reach(self.charter, relay=relay, eyes=Seeing(), repo=home)
        text, failed, images = await reach.look(self.genesis, {"place": "the stairs at my house", "from": "west",
                                                               "metres": 6})
        self.assertFalse(failed, text)
        self.assertTrue(asked[-1][0].startswith("place:the stairs at my house|west|6"), asked)
        self.assertIn("the lodge front stair from the west", text, "the place as the world resolved it")
        self.assertEqual(len(images), 1)
        text, failed, _ = await reach.picture(self.genesis, {"place": "last look"})
        self.assertFalse(failed, text)
        self.assertEqual(photos[-1][0], images[0].read_bytes(), "exactly the picture Genesis saw")
        self.assertTrue(photos[-1][1].startswith("Lodge front stair from the west: what Genesis saw at"), photos[-1][1])
        # A place asked of send_picture is shown to Genesis first, not sent (16 Oct: one sent unseen was the wrong room).
        text, failed, seen = await reach.picture(self.genesis, {"place": "my computer room"})
        self.assertFalse(failed, text)
        self.assertTrue(text.startswith("Not sent yet") and len(seen) == 1 and len(photos) == 1, text)
        self.assertTrue(asked[-1][0].startswith("place:my computer room"), asked)
        text, failed, _ = await reach.picture(self.genesis, {"place": "last look"})
        self.assertFalse(failed, text)
        self.assertEqual(len(photos), 2, "sent once seen")
        text, failed, images = await reach.look(self.genesis, {"place": "the moon"})
        self.assertTrue(failed and "Places: lodge, lodge front stair, jetty" in text, text)
        for bad in ({"place": "x"}, {"place": "the jetty", "metres": 500}, {"place": "the jetty", "from": "below"}):
            text, failed, images = await reach.look(self.genesis, bad)
            self.assertTrue(failed and not images, (bad, text))
        builder = self.charter.get("builder")
        text, failed, images = await reach.look(builder, {"place": "the jetty"})
        self.assertTrue(failed and "Sends you pictures" in text, "only with the grant")

    def test_a_picture_is_seen_once_and_kept_as_words(self):
        from agora_sidecar.agent import ToolResult, shown_once, tool_content
        image = Path(os.environ["AGORA_HOME"]) / "seen.jpg"
        image.write_bytes(b"\xff\xd8\xff\xe0 a picture")
        content = tool_content(ToolResult("You're looking at the jetty.", images=[image]))
        self.assertEqual([part["type"] for part in content], ["text", "image"])
        self.assertEqual(tool_content(ToolResult("words only")), "words only")
        turn = [{"role": "assistant", "content": [{"type": "tool_use", "id": "t1", "name": "look_at", "input": {}}]},
                {"role": "user", "content": [{"type": "tool_result", "tool_use_id": "t1", "content": content}]}]
        kept = shown_once(turn)
        self.assertEqual(kept[0], turn[0])
        parts = kept[1]["content"][0]["content"]
        self.assertEqual([part["type"] for part in parts], ["text", "text"], "no picture in the transcript")
        self.assertNotIn("base64", json.dumps(kept))


class Jobs:
    def __init__(self):
        self.items = [{"id": "jb_12345678", "agent_id": "correspondent", "title": "A brief", "state": "running",
                       "line": "Reading", "runs": [], "limits": {"minutes": 30, "runs": 1}}]
        self.stopped = []

    def get(self, job_id):
        return next((j for j in self.items if j["id"] == job_id), None)

    async def stop(self, job_id, by="you"):
        self.stopped.append((job_id, by))
        self.get(job_id)["state"] = "stopped"


class TimedTests(Base):
    async def test_interrupt_it_in_five_minutes_if_not_done(self):
        now = [datetime(2026, 10, 11, 17, 20, tzinfo=timezone.utc)]
        watches = Watches(self.charter, clock=lambda: now[0])
        jobs = Jobs()
        reach = Reach(self.charter, jobs=jobs)
        watches.jobs, watches.timed = jobs, reach.timed
        watch = watches.add("genesis", "time", at="in 5 minutes", about="Interrupt the brief", check="jb_12345678",
                            then="stop")
        self.assertEqual(watch["ref"], (now[0] + timedelta(minutes=5)).isoformat())
        job_watch = watches.add("genesis", "job", ref="jb_12345678", about="When the brief is done")
        self.assertEqual(job_watch["title"], "A brief")
        now[0] += timedelta(minutes=6)
        await watches.tick()
        await asyncio.gather(*reach.tasks)
        self.assertEqual(jobs.stopped, [("jb_12345678", "Genesis' timer, as you asked")])
        self.assertEqual(watches.get(watch["id"])["status"], "fired")
        self.assertIn("stopped it", watches.get(watch["id"])["hits"][0]["text"])

    async def test_a_timed_stop_isnt_set_after_reading(self):
        watches = Watches(self.charter)
        watches.jobs = Jobs()
        result = await run_tool_async(self.genesis, self.charter, ContractorStore("genesis"), "watch", {
            "what": "time", "at": "in 5 minutes", "about": "stop it", "check": "jb_12345678", "then": "stop"},
            turn={"mail_read": True}, watches=watches)
        self.assertTrue(result.is_error)
        self.assertEqual(watches.active(), [])


if __name__ == "__main__":
    unittest.main()
