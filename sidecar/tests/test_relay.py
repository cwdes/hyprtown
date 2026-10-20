"""Genesis' line to the phone: who it listens to, which presses count, where decisions go, the token, and presence.

No network and no Keychain: Telegram is the in-memory stand-in, or the real transport pointed at a dead address on
this Mac; the token lookup is a stand-in too. Every folder made here is removed afterwards."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import logging
import os
import subprocess
import tempfile
import time
import unittest
from unittest import mock
from pathlib import Path

os.environ.setdefault("AGORA_HOME", tempfile.gettempdir())  # replaced per test, before anything reads it

from agora_sidecar.agent import run_tool
from agora_sidecar.charter import Charter
from agora_sidecar.checks import FakeChecks
from agora_sidecar import relay as relay_module
from agora_sidecar import telegram as telegram_module
from agora_sidecar.relay import PHONE, Relay, defang, quoted
from agora_sidecar.runs import Runs
from agora_sidecar.store import ContractorStore
from agora_sidecar.tasks import TaskRunner
from agora_sidecar.telegram import SECURITY, FakeTelegram, TelegramError, UrlTransport, keychain_token, store_command

CHAT, USER = 5551, 5551
TOKEN = "123456789:AAH-secret-Token_" + "x" * 20
DRAFT = {"name": "Coach", "role": "Fitness planning", "description": "Plans workouts.",
         "persona": "You are encouraging.", "capabilities": ["memory.notebook"], "reason": "The user trains."}
REPO_FILES = {
    "scripts/nordic/boardwalks.gd": "extends RefCounted\n\nstatic func _place() -> void:\n\tpass\n",
    "data/charter.json": "{}\n",
    "docs/NORDIC_LAYOUT.md": "# Nordic layout\n\nA test layout.\n",
    "project.godot": "config_version=5\n",
    ".gitignore": ".godot/\nassets/external/\nscenes/nordic_environment.scn\n",
}


class Clock:
    def __init__(self):
        self.now = 1_800_000_000.0

    def __call__(self):
        return self.now


def message(chat_id, user_id, text, chat_type="private", is_bot=False, **extra):
    person = {"id": user_id, "is_bot": is_bot, "first_name": "Someone"}
    return {"message": {"message_id": 1, "from": person, "chat": {"id": chat_id, "type": chat_type}, "text": text,
                        **extra}}


def press(chat_id, user_id, message_id, data, callback_id="cb"):
    return {"callback_query": {"id": callback_id, "from": {"id": user_id, "is_bot": False, "first_name": "Someone"},
                               "message": {"message_id": message_id, "chat": {"id": chat_id, "type": "private"}},
                               "data": data}}


class RelayTestCase(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        self.home = Path(home.name)
        self.charter = Charter()
        support.ask_first(self.charter, "builder", "world.change")  # the phone decides tasks that wait for the owner
        self.published = []
        self.decided = []
        self.fake = FakeTelegram()
        self.clock = Clock()
        self.relay = self.make_relay(transport=self.fake)

    def make_relay(self, runs=None, **options):
        async def publish(payload):
            self.published.append(json.loads(json.dumps(payload)))

        async def on_decided(approval):
            self.decided.append(approval)

        return Relay(self.charter, runs, False, publish, on_decided, clock=self.clock, **options)

    def pair(self):
        self.relay.chat = {"id": CHAT, "user": USER, "name": "Owner", "paired_at": "2026-09-30T10:00:00+00:00"}

    async def receive(self, *updates):
        for update in updates:
            self.fake.push(update)
        await self.relay.poll_once(0)

    def approval(self, approval_id):
        return next(a for a in self.charter.approvals() if a["id"] == approval_id)

    def propose_contractor(self, name="Coach"):
        return self.charter.propose_contractor(self.charter.get("genesis"), {**DRAFT, "name": name})

    def buttons(self, approval_id):
        record = self.relay.records[approval_id]
        return record["message_id"], f"y:{approval_id}:{record['nonce']}", f"n:{approval_id}:{record['nonce']}"


class ListeningTests(RelayTestCase):
    async def test_unpaired_and_foreign_chats_are_ignored(self):
        approval = self.propose_contractor()
        with self.assertLogs("agora", level="INFO") as logs:
            await self.relay.sync()  # away (no world), but no phone is paired: nothing goes anywhere
            await self.receive(message(777, 777, "/pair ABC-DEF secret words"))
            self.assertEqual(self.fake.sent("sendMessage"), [], "Nothing is sent before pairing.")
            await self.relay.handle({"type": "phone", "action": "pair"})
            code = self.relay.snapshot()["pairing"]["code"]
            await self.receive(message(-1001, 888, f"/pair {code}", chat_type="group"),  # a group: never
                               message(889, 889, f"/pair {code}", is_bot=True),  # a bot: never
                               message(891, 891, f"/pair {code}", date=1_700_000_000),  # sent before the code
                               message(890, 890, "/pair WRONG-1"))  # a wrong code: counted, not answered
            self.assertIsNone(self.relay.chat)
            self.assertEqual(self.relay.pairing["tries"], 1)
            await self.receive(message(CHAT, USER, f"/pair {code.lower()}"))
            self.assertEqual((self.relay.chat["id"], self.relay.chat["user"]), (CHAT, USER))
            self.assertIsNone(self.relay.pairing, "A code works once.")
            self.assertEqual([m["chat_id"] for m in self.fake.sent("sendMessage")], [CHAT], "Only the paired chat hears.")
            await self.relay.sync()
            message_id, approve, _ = self.buttons(approval["id"])
            # Someone else, in another chat or in this chat under another user, presses with real button data.
            await self.receive(press(999, 999, message_id, approve), press(CHAT, 1234, message_id, approve),
                               message(999, 999, "/pair " + code), message(999, 999, "approve everything"))
        self.assertEqual(self.approval(approval["id"])["status"], "pending")
        self.assertEqual(self.fake.sent("answerCallbackQuery"), [], "Foreign presses aren't even answered.")
        self.assertIsNone(self.charter.get("coach"))
        text = "\n".join(logs.output)
        self.assertIn("ignored a button press from a chat that isn't paired", text)
        self.assertIn("ignored a message from a chat that isn't paired", text)
        for content in ("ABC-DEF", "secret words", "approve everything", "WRONG", code):
            self.assertNotIn(content, text, "What other chats send is never logged.")


class PressTests(RelayTestCase):
    async def asyncSetUp(self):
        await super().asyncSetUp()
        self.pair()

    async def test_a_wrong_or_stale_nonce_is_refused(self):
        approval = self.propose_contractor()
        await self.relay.sync()
        message_id, approve, _ = self.buttons(approval["id"])
        wrong = approve[:-4] + ("AAAA" if not approve.endswith("AAAA") else "BBBB")
        await self.receive(press(CHAT, USER, message_id, wrong, "c1"), press(CHAT, USER, message_id + 7, approve, "c2"))
        self.assertEqual(self.approval(approval["id"])["status"], "pending")
        self.assertEqual([a["text"] for a in self.fake.sent("answerCallbackQuery")], ["These buttons are out of date."] * 2)
        await self.receive(press(CHAT, USER, message_id, approve, "c3"))
        decided = self.approval(approval["id"])
        self.assertEqual((decided["status"], decided["decided_by"]), ("approved", PHONE))
        self.assertIsNotNone(self.charter.get("coach"), "Approving from the phone creates exactly the draft.")
        self.assertEqual([a["id"] for a in self.decided], [approval["id"]], "The worlds are told, as for a click.")
        edit = self.fake.sent("editMessageText")[-1]
        self.assertIn("Created from your phone", edit["text"])
        self.assertNotIn("reply_markup", edit, "Its buttons go.")
        self.assertTrue(self.relay.phone_active(), "Deciding on the phone: what follows from it goes there too.")
        # The same press again (Telegram can deliver one twice): its nonce is spent.
        await self.receive(press(CHAT, USER, message_id, approve, "c4"))
        self.assertEqual(self.fake.sent("answerCallbackQuery")[-1]["text"], "These buttons are out of date.")
        self.assertEqual(len(self.decided), 1)

    async def test_a_press_that_cant_count_says_so_in_a_popup_and_in_the_log(self):
        approval = self.propose_contractor()
        await self.relay.sync()
        message_id, approve, _ = self.buttons(approval["id"])
        self.charter.resolve(approval["id"], "reject")  # decided in the world before the press arrives
        with self.assertLogs("agora", level="INFO") as logs:
            await self.receive(press(CHAT, USER, message_id, approve, "late"))
        answer = self.fake.sent("answerCallbackQuery")[-1]
        self.assertEqual((answer["text"], answer.get("show_alert")), ("This was already decided.", True))
        self.assertIn(f"phone: a press on {approval['id']} arrived", "\n".join(logs.output))
        self.assertIn(f"phone: a press on {approval['id']} came after it was decided", "\n".join(logs.output))
        with self.assertLogs("agora", level="INFO") as logs:
            await self.receive(press(CHAT, USER, message_id, "y:apr_0000:" + "A" * 16, "stale"))
        self.assertEqual(self.fake.sent("answerCallbackQuery")[-1].get("show_alert"), True)
        self.assertIn("phone: a press on apr_0000 was out of date", "\n".join(logs.output))

    async def test_a_stalled_long_poll_is_given_up_and_the_press_still_counts(self):
        approval = self.propose_contractor()
        await self.relay.sync()
        message_id, approve, _ = self.buttons(approval["id"])
        quiet, answered = asyncio.Event(), self.fake.call
        polls = []

        async def call(method, params=None, **options):  # the first poll rides a connection that went quiet
            if method == "getUpdates":
                polls.append(params["offset"])
                if len(polls) == 1:
                    await quiet.wait()
            return await answered(method, params, **options)

        self.fake.call = call
        self.fake.push(press(CHAT, USER, message_id, approve, "p1"))
        with mock.patch("agora_sidecar.relay.STALLED_AFTER", 0.05):
            with self.assertRaisesRegex(TelegramError, "stalled"):
                await self.relay.poll_once(0)
            await self.relay.poll_once(0)
        self.assertEqual(polls[0], polls[1], "Asked again from the same place: nothing was skipped.")
        decided = self.approval(approval["id"])
        self.assertEqual((decided["status"], decided["decided_by"]), ("approved", PHONE))

    async def test_a_long_poll_outlasts_its_wait_and_the_relay_gives_up_last(self):
        seen = []
        answered = self.fake.call

        async def call(method, params=None, **options):
            if method == "getUpdates":
                seen.append((params["timeout"], options["timeout"]))
            return await answered(method, params, **options)

        self.fake.call = call
        await self.relay.poll_once(0)
        wait, http = seen[0]
        self.assertGreater(http, wait, "The request's read limit is longer than the long poll's wait.")
        self.assertGreater(relay_module.STALLED_AFTER, telegram_module.LONG_POLL_GRACE,
                           "The request ends itself before the relay abandons it, so no poll is left open at Telegram.")

    async def test_a_held_up_server_is_noted_in_the_log(self):
        with mock.patch("agora_sidecar.relay.BUSY_AFTER", 0.2), self.assertLogs("agora", level="WARNING") as logs:
            watcher = asyncio.create_task(self.relay._lag())
            await asyncio.sleep(0.05)
            time.sleep(1.5)  # something holding the event loop up
            await asyncio.sleep(1.2)
            watcher.cancel()
            await asyncio.gather(watcher, return_exceptions=True)
        self.assertIn("phone: the server was busy for", "\n".join(logs.output))

    async def test_a_tidy_up_is_decided_from_the_phone(self):
        tidied = []
        self.charter.register("mail.tidy", lambda approval: tidied.append(approval["id"]), lambda approval: None)
        payload = {"account": "you@example.com", "uidvalidity": 1, "manual": [],
                   "archive": [{"uid": 4102, "message_id": "<a@shop.example>", "from": "Shop Weekly", "subject": "Big Sale"},
                               {"uid": 4103, "message_id": "<b@x.example>", "from": "evil.example/login", "subject": "Hi"}],
                   "unsubscribe": [{"key": "weekly.shopweekly.example", "name": "Shop Weekly", "address": "",
                                    "url": "https://shopweekly.example/u/1", "host": "shopweekly.example", "count": 3}]}
        approval = self.charter.file("mail.tidy", self.charter.get("correspondent"),
                                     "Tidy your inbox: archive 2 messages and leave 1 list", payload)
        await self.relay.sync()
        sent = self.fake.sent("sendMessage")[-1]
        self.assertIn("<b>Mailman asks to tidy your inbox:</b> archive 2 messages and leave 1 mailing list.",
                      sent["text"])
        self.assertIn("<code>evil.example/login</code>", sent["text"], "A sender's name is never a link.")
        self.assertNotIn("Big Sale", sent["text"], "Subjects stay off the phone.")
        self.assertIn("Nothing is deleted and no email is sent.", sent["text"])
        self.assertEqual(sent["reply_markup"]["inline_keyboard"][0][0]["text"], "✓ Tidy up")
        message_id, approve, _ = self.buttons(approval["id"])
        await self.receive(press(CHAT, USER, message_id, approve, "tidy"))
        decided = self.approval(approval["id"])
        self.assertEqual((decided["status"], decided["decided_by"]), ("approved", PHONE))
        self.assertEqual(tidied, [approval["id"]], "Approving from the phone runs the same tidy-up as a click.")
        self.assertIn("Tidying now.", self.fake.sent("editMessageText")[-1]["text"])

    async def test_a_job_is_decided_from_the_phone_and_the_labs_says_nothing_of_its_work(self):
        """DECISIONS 168: job.start is decidable from the phone, its words made from the record."""
        started = []
        self.charter.register("job.start", lambda approval: started.append(approval["id"]), lambda approval: None)
        payload = {"job_id": "jb_0000aaaa", "title": "County data", "goal": "What did the county send back?",
                   "plan": ["Load it", "Count it"], "may": ["Read with its own permissions"], "engine": "look",
                   "limits": {"runs": 3, "minutes": 120}, "after_reading": True, "capability": ""}
        approval = self.charter.file("job.start", self.charter.get("correspondent"), "Job: County data", payload)
        await self.relay.sync()
        sent = self.fake.sent("sendMessage")[-1]
        self.assertIn("<b>Mailman asks to take on a job:</b> County data", sent["text"])
        self.assertIn("Asked after reading other people's words", sent["text"])
        self.assertIn("At most 3 runs and 120 minutes.", sent["text"])
        self.assertEqual(sent["reply_markup"]["inline_keyboard"][0][0]["text"], "✓ Approve the job")
        message_id, approve, _ = self.buttons(approval["id"])
        await self.receive(press(CHAT, USER, message_id, approve, "job"))
        self.assertEqual((self.approval(approval["id"])["decided_by"], started), (PHONE, [approval["id"]]))
        self.assertIn("It starts now.", self.fake.sent("editMessageText")[-1]["text"])
        lab = self.charter.file("job.start", self.charter.get("lab"), "A job on the data project",
                                {**payload, "job_id": "jb_0000bbbb", "engine": "lab", "goal": "Trace Acme Supply Co."})
        await self.relay.sync()
        text = self.fake.sent("sendMessage")[-1]["text"]
        self.assertIn("a job on your data project", text)
        self.assertNotIn("Acme", text, "the Lab's goal stays in the Lab")
        self.assertTrue(self.relay.decidable(lab))

    async def test_undo_on_a_change_merged_on_its_own_works_once_from_the_paired_chat(self):
        undone = []

        async def undo(run_id):
            undone.append(run_id)
            return "Undone from your phone: commit 1a2b3c4d puts the change's files back as they were."
        self.relay.on_undo = undo
        self.assertEqual(self.relay.notify("builder", "I put “Lamps” into your world on my own.", "",
                                           undo="run_0000abcd"), "queued")
        await self.relay.flush()
        sent = self.fake.sent("sendMessage")[-1]
        button = sent["reply_markup"]["inline_keyboard"][-1][0]
        self.assertEqual(button["text"], "Undo")
        message_id = self.relay.undos["run_0000abcd"]["message_id"]
        forged = button["callback_data"][:-4] + "AAAA"
        await self.receive(press(999, 999, message_id, button["callback_data"]),  # another chat: ignored
                           press(CHAT, USER, message_id, forged, "forged"),       # a wrong nonce
                           press(CHAT, USER, message_id + 1, button["callback_data"], "other"))  # another message
        self.assertEqual(undone, [])
        await self.receive(press(CHAT, USER, message_id, button["callback_data"], "undo"))
        await self.receive(press(CHAT, USER, message_id, button["callback_data"], "again"))
        self.assertEqual(undone, ["run_0000abcd"], "once, and only from the paired chat with its own nonce")
        self.assertIn("Undone from your phone", self.fake.sent("editMessageText")[-1]["text"])
        self.assertEqual(self.fake.sent("answerCallbackQuery")[-1]["text"], "This button is out of date.")

    async def test_a_world_change_s_message_comes_after_its_before_and_after_pictures(self):
        # The before/after pictures go to the phone with the message. A run's newest pictures (as merged),
        # each a plain JPEG in the run's own folder, go just before the message, once.
        run_id = "run_0000abcd"
        folder = self.home / "runs" / run_id / "outcome"
        folder.mkdir(parents=True)
        for side in ("before", "after"):
            (folder / f"{side}_0.jpg").write_bytes(b"\xff\xd8\xff\xe0 " + side.encode())
        outside = self.home / "outside.jpg"
        outside.write_bytes(b"\xff\xd8\xff\xe0 not the run's")
        (folder / "evil.jpg").symlink_to(outside)
        pairs = [{"view": "view:Overview", "before": "", "after": "outcome/evil.jpg"},  # leads outside: skipped
                 {"view": "place:lodge front stair|west|6", "before": "outcome/before_0.jpg", "after": "outcome/after_0.jpg"}]
        runs = type("Runs", (), {"snapshots": {run_id: {"id": run_id, "artifacts": [
            {"kind": "pictures", "body": json.dumps({"pairs": [{"view": "view:Hall", "after": "outcome/after_0.jpg"}]})},
            {"kind": "pictures", "body": json.dumps({"pairs": pairs})}]}}})()
        self.relay = self.make_relay(runs=runs, transport=self.fake)
        self.pair()
        self.assertEqual(self.relay.notify("builder", "I put “Stairs” into your world on my own.", "", undo=run_id,
                                           run=run_id), "queued")
        await self.relay.flush()
        photos = self.fake.sent("sendPhoto")
        self.assertEqual([photo["caption"] for photo in photos],
                         ["Before · lodge front stair", "After · lodge front stair"])
        self.assertIn("Stairs", self.fake.sent("sendMessage")[-1]["text"], "then the message itself")
        self.relay.notify("builder", "Another change", "", run="../../etc")
        await self.relay.flush()
        self.assertEqual(len(self.fake.sent("sendPhoto")), 2, "only a run's own id, and only once")

    async def test_undo_keeps_working_after_a_restart_once_and_until_it_expires(self):
        undone = []

        async def undo(run_id):
            undone.append(run_id)
            return "Undone from your phone: commit 1a2b3c4d puts the change's files back as they were."
        self.pair()
        self.relay.save()
        self.relay.on_undo = undo
        for run_id in ("run_0000abcd", "run_0000ef01"):
            self.relay.notify("builder", "I put “Lamps” into your world on my own.", "", undo=run_id)
        await self.relay.flush()
        buttons = [m["reply_markup"]["inline_keyboard"][-1][0]["callback_data"] for m in self.fake.sent("sendMessage")[-2:]]
        ids = [self.relay.undos[run]["message_id"] for run in ("run_0000abcd", "run_0000ef01")]
        saved = json.loads((self.home / "telegram.json").read_text())
        self.assertEqual(set(saved["undos"]), {"run_0000abcd", "run_0000ef01"})
        self.assertEqual(oct((self.home / "telegram.json").stat().st_mode & 0o777), "0o600")

        # A restart: a new relay reads the buttons back; a forged nonce still does nothing, the real one works once.
        restarted = self.make_relay(transport=self.fake)
        restarted.on_undo = undo
        self.relay = restarted
        forged = buttons[0][:-4] + "AAAA"
        await self.receive(press(CHAT, USER, ids[0], forged, "forged"), press(999, 999, ids[0], buttons[0], "other chat"))
        self.assertEqual(undone, [])
        await self.receive(press(CHAT, USER, ids[0], buttons[0], "undo"))
        self.assertEqual(undone, ["run_0000abcd"])

        # Another restart: the used one stays used; the other expires after UNDO_SECONDS.
        self.relay = self.make_relay(transport=self.fake)
        self.relay.on_undo = undo
        self.clock.now += relay_module.UNDO_SECONDS + 1
        await self.receive(press(CHAT, USER, ids[0], buttons[0], "again"), press(CHAT, USER, ids[1], buttons[1], "late"))
        self.assertEqual(undone, ["run_0000abcd"], "once across restarts, and not after it expires")
        self.assertEqual(self.fake.sent("answerCallbackQuery")[-1]["text"], "This button is out of date.")

    async def test_undo_buttons_from_before_an_unpairing_do_nothing(self):
        undone = []

        async def undo(run_id):
            undone.append(run_id)
            return "Undone."
        self.pair()
        self.relay.on_undo = undo
        self.relay.notify("builder", "I put “Lamps” into your world on my own.", "", undo="run_0000abcd")
        await self.relay.flush()
        data = self.fake.sent("sendMessage")[-1]["reply_markup"]["inline_keyboard"][-1][0]["callback_data"]
        message_id = self.relay.undos["run_0000abcd"]["message_id"]
        await self.relay.unpair()
        self.pair()  # the same phone pairs again
        self.relay.save()
        self.relay = self.make_relay(transport=self.fake)
        self.relay.on_undo = undo
        await self.receive(press(CHAT, USER, message_id, data, "old"))
        self.assertEqual(undone, [])

    async def test_a_request_decided_before_the_bot_is_there_is_edited_once_it_is(self):
        approval = self.propose_contractor("Coach")
        await self.relay.sync()
        bot, self.relay.bot = self.relay.bot, None  # a restart, before the Keychain answers
        self.charter.resolve(approval["id"], "reject")
        await self.relay.sync()
        self.assertEqual((self.relay.records[approval["id"]]["open"], self.relay.records[approval["id"]]["nonce"]),
                         (True, None))
        self.relay.bot = bot
        await self.relay.sync()
        self.assertIn("Rejected in Hyprtown", self.fake.sent("editMessageText")[-1]["text"])
        self.assertFalse(self.relay.records[approval["id"]]["open"])

    async def test_an_approval_decided_elsewhere_is_refused(self):
        first, second = self.propose_contractor("Coach"), self.propose_contractor("Scout")
        await self.relay.sync()
        _, approve_first, _ = self.buttons(first["id"])
        first_message = self.relay.records[first["id"]]["message_id"]
        second_message, _, reject_second = self.buttons(second["id"])
        # Decided in the world: the next check edits the message and its buttons stop working.
        self.charter.resolve(first["id"], "reject")
        await self.relay.sync()
        edit = self.fake.sent("editMessageText")[-1]
        self.assertEqual(edit["message_id"], first_message)
        self.assertIn("Rejected in Hyprtown", edit["text"])
        self.assertNotIn("reply_markup", edit)
        await self.receive(press(CHAT, USER, first_message, approve_first))
        self.assertEqual(self.approval(first["id"])["status"], "rejected", "A press can't overturn a decision.")
        # Decided in the world a moment before the press arrives, before any check ran.
        self.charter.resolve(second["id"], "approve")
        await self.receive(press(CHAT, USER, second_message, reject_second))
        decided = self.approval(second["id"])
        self.assertEqual((decided["status"], decided["decided_by"]), ("approved", "you"))
        self.assertEqual(self.fake.sent("answerCallbackQuery")[-1]["text"], "This was already decided.")
        self.assertIn("Created in Hyprtown", self.fake.sent("editMessageText")[-1]["text"])
        self.assertEqual(self.decided, [], "Nothing was decided from the phone.")


class ReplacedCardTests(RelayTestCase):
    async def test_a_request_that_replaces_one_on_the_phone_goes_silently(self):
        """DECISIONS 259: the same publish asked again on newer commits doesn't ring the phone a second time; the old
        message says it was replaced and its buttons stop working; a new request still rings."""
        self.pair()
        builder = self.charter.get("builder")
        payload = {"branch": "main", "remote": "origin", "remote_branch": "main", "repo_name": "o/r",
                   "sha": "a" * 40, "remote_sha": "b" * 40, "ahead": 1, "commits": [{"sha": "aaaaaaaa", "subject": "x"}]}
        first = self.charter.file("repo.publish", builder, "Publish main to GitHub (1 commit)", payload)
        await self.relay.sync()
        self.assertNotIn("disable_notification", self.fake.sent("sendMessage")[-1], "A new request rings.")
        self.charter.withdraw(first["id"], "Replaced by a newer request.")
        second = self.charter.file("repo.publish", builder, "Publish main to GitHub (2 commits)",
                                   {**payload, "sha": "c" * 40, "ahead": 2, "replaces": first["id"]})
        await self.relay.sync()
        sent = self.fake.sent("sendMessage")
        self.assertEqual(len(sent), 2)
        self.assertTrue(sent[-1]["disable_notification"], "The replacement goes without a sound.")
        self.assertIn("2 commits", sent[-1]["text"])
        self.assertIn("Replaced by a newer request", self.fake.sent("editMessageText")[-1]["text"])
        self.assertTrue(self.relay.records[second["id"]]["open"])
        self.assertFalse(self.relay.records[first["id"]]["open"], "The old message's buttons stop working.")
        # Its buttons pass the same checks as any request's: the old message's press is refused, the new one decides.
        self.charter.register("repo.publish", lambda approval: None)
        old_message = self.relay.records[first["id"]]["message_id"]
        await self.receive(press(CHAT, USER, old_message, f"y:{first['id']}:{'A' * 16}", "c1"))
        self.assertEqual(self.approval(second["id"])["status"], "pending")
        message_id, approve, _ = self.buttons(second["id"])
        await self.receive(press(CHAT, USER, message_id, approve, "c2"))
        decided = self.approval(second["id"])
        self.assertEqual((decided["status"], decided["decided_by"]), ("approved", PHONE))
        # A request of another kind that names it, or one claiming to replace a card of another kind, rings.
        sync = self.charter.file("repo.sync", builder, "Merge GitHub's changes", {**payload, "replaces": second["id"]})
        self.assertFalse(self.relay.replaces_sent(sync))
        self.charter.withdraw(sync["id"], "test")
        other = self.charter.file("repo.publish", builder, "Publish dev", {**payload, "branch": "dev",
                                                                           "replaces": second["id"]})
        self.assertFalse(self.relay.replaces_sent(other), "Another branch: another question.")


class DeskCardTests(RelayTestCase):
    """DECISIONS 221: desk merges and run starts, More room and new projects are decided from the phone, the Lab's
    and a sensitive desk's as counts only; Genesis can have a waiting card sent again."""

    async def asyncSetUp(self):
        await super().asyncSetUp()
        self.pair()
        self.done = []
        for kind in ("lab.start", "lab.merge", "board.extend", "project.new"):
            self.charter.register(kind, lambda a: self.done.append(("approve", a["kind"])),
                                  lambda a: self.done.append(("reject", a["kind"])))

    def merge_payload(self, **extra):
        return {"run_id": "run_0000aaaa", "title": "Trace Acme Supply Co.", "sha": "abcdef1234567890",
                "stat": {"files": ["scripts/acme_fetch.py"], "added": 12, "removed": 1}, "outputs": ["acme.csv"],
                "checks": {"passed": True, "steps": [{"name": "tests", "passed": True, "seconds": 3}]},
                "asks_because": "its code reaches the network: scripts/acme_fetch.py “urlopen('https://evil.example')”",
                **extra}

    async def test_a_desk_change_is_merged_from_the_phone_and_the_labs_says_only_counts(self):
        with mock.patch.object(relay_module.projects, "entry", return_value={"readable": {"sensitive": False}}):
            desk = self.charter.file("lab.merge", self.charter.get("builder"), "Review a change to the maps project",
                                     self.merge_payload(project="maproom", project_name="the maps project"))
            await self.relay.sync()
        text = self.fake.sent("sendMessage")[-1]
        self.assertIn("change to the maps project is ready for review:</b> Trace Acme", text["text"])
        self.assertIn("scripts/acme_fetch.py", text["text"])
        self.assertIn("<code>https://evil.example')”</code>", text["text"], "why it asks quotes code: never a link")
        self.assertEqual(text["reply_markup"]["inline_keyboard"][0][0]["text"], "✓ Merge")
        message_id, approve, _ = self.buttons(desk["id"])
        await self.receive(press(CHAT, USER, message_id, approve, "m"))
        self.assertEqual((self.approval(desk["id"])["decided_by"], self.done), (PHONE, [("approve", "lab.merge")]))
        lab = self.charter.file("lab.merge", self.charter.get("lab"), "Review a change to the data project",
                                self.merge_payload())
        await self.relay.sync()
        text = self.fake.sent("sendMessage")[-1]["text"]
        self.assertIn("1 file changed, +12 −1.", text)
        self.assertIn("reaches the network", text)
        for word in ("Acme", "acme", "evil"):
            self.assertNotIn(word, text, "the Lab's title, files and findings stay in the Lab")
        self.assertTrue(self.relay.decidable(lab))

    async def test_more_room_and_a_new_project_are_decided_from_the_phone(self):
        plain = {"ran_out": "What ran out: its 5 runs are used.", "approve": "Approve: it gets 3 more runs.",
                 "reject": "Reject: it stops here and tells you what it got done."}
        room = self.charter.file("board.extend", self.charter.get("genesis"),
                                 "More room for “Cross-state analysis”? It stopped because its 5 runs are used.",
                                 {"item_id": "bi_0000aaaa", "why": "its 5 runs are used", "plain": plain})
        await self.relay.sync()
        sent = self.fake.sent("sendMessage")[-1]
        self.assertIn("What ran out: its 5 runs are used.", sent["text"])
        self.assertEqual([b["text"] for b in sent["reply_markup"]["inline_keyboard"][0]],
                         ["✓ Give it more room", "Stop it"])
        message_id, _, reject = self.buttons(room["id"])
        await self.receive(press(CHAT, USER, message_id, reject, "r"))
        self.assertEqual(self.done, [("reject", "board.extend")])
        self.assertIn("Stopped from your phone", self.fake.sent("editMessageText")[-1]["text"])
        new = self.charter.file("project.new", self.charter.get("genesis"), "Start a new project: Maps", {
            "entry": {"name": "Maps", "agent": {"name": "Cartographer"}}, "folder": "~/Projects/maps",
            "does": ["Makes the folder ~/Projects/maps (it doesn't exist yet) and writes nothing outside it."],
            "grants": ["Its tasks may change only .py files under src/."], "dry_run": {"passed": True, "steps": [1]}})
        await self.relay.sync()
        text = self.fake.sent("sendMessage")[-1]["text"]
        self.assertIn("asks to start a new project:</b> Maps, at ~/Projects/maps, with Cartographer at a desk.", text)
        self.assertIn("Its tasks may change only .py files under src/.", text)
        message_id, approve, _ = self.buttons(new["id"])
        await self.receive(press(CHAT, USER, message_id, approve, "n"))
        self.assertEqual(self.done[-1], ("approve", "project.new"), "the press is the confirmation: nothing else asks")

    async def test_genesis_has_a_waiting_card_sent_again_with_fresh_buttons(self):
        self.relay.worlds_changed(1)
        self.relay.presence(3)  # the owner is in the world: nothing goes on its own
        start = self.charter.file("lab.start", self.charter.get("lab"), "Start a task on the data project",
                                  {"title": "Trace Acme Supply Co.", "brief": "Trace them " * 4})
        await self.relay.sync()
        self.assertEqual(self.fake.sent("sendMessage"), [])
        self.assertEqual(await self.relay.resend("apr_ffff0000"), (
            "Not sent: apr_ffff0000 isn't waiting for the owner (decided, or no such request).", True))
        words, failed = await self.relay.resend(start["id"])
        self.assertFalse(failed)
        self.assertIn(f"{start['id']} (lab.start, with its buttons)", words)
        self.assertNotIn("Acme", self.fake.sent("sendMessage")[-1]["text"], "the Lab's: counts only")
        first_id, first_approve, _ = self.buttons(start["id"])
        await self.relay.resend()  # no id: every waiting card
        self.assertIn("Sent again below.", self.fake.sent("editMessageText")[-1]["text"])
        await self.receive(press(CHAT, USER, first_id, first_approve, "old"))
        self.assertEqual(self.fake.sent("answerCallbackQuery")[-1]["text"], "These buttons are out of date.")
        message_id, approve, _ = self.buttons(start["id"])
        await self.receive(press(CHAT, USER, message_id, approve, "new"))
        self.assertEqual(self.done, [("approve", "lab.start")])


def git(repo, *args):
    return subprocess.run(["git", *args], cwd=repo, capture_output=True, text=True, check=True).stdout.strip()


class MergeFromPhoneTests(RelayTestCase):
    async def asyncSetUp(self):
        await super().asyncSetUp()
        os.environ["AGORA_RUN_SPEED"] = "400"
        self.addCleanup(os.environ.pop, "AGORA_RUN_SPEED", None)
        folder = tempfile.TemporaryDirectory(prefix="agora-repo-")
        self.addCleanup(folder.cleanup)
        self.repo = Path(folder.name)
        for relative, text in REPO_FILES.items():
            (self.repo / relative).parent.mkdir(parents=True, exist_ok=True)
            (self.repo / relative).write_text(text)
        git(self.repo, "init", "-q", "-b", "main")
        git(self.repo, "config", "user.name", "Test")
        git(self.repo, "config", "user.email", "test@example.invalid")
        git(self.repo, "add", "-A")
        git(self.repo, "commit", "-qm", "init")
        self.runs = Runs(self.publish_run)
        self.runner = TaskRunner(self.runs, self.charter, fake=True, on_approvals=self.nothing, checks=FakeChecks(),
                                 repo=self.repo)
        self.relay = self.make_relay(self.runs, transport=self.fake)
        self.pair()

    async def publish_run(self, payload):
        pass

    async def nothing(self):
        pass

    async def wait_for(self, predicate, timeout=20.0):
        loop = asyncio.get_running_loop()
        deadline = loop.time() + timeout
        while not predicate():
            self.assertLess(loop.time(), deadline, "timed out")
            await asyncio.sleep(0.01)

    async def review_from_the_phone(self, title):
        """Builder proposes; the phone approves the start; the task runs to its review, which reaches the phone."""
        result = run_tool(self.charter.get("builder"), self.charter, ContractorStore("builder"), "propose_task",
                          {"title": title, "brief": "Record this in the builder log; nothing else changes.",
                           "budget_usd": 1.0})
        self.assertFalse(result.is_error, result.text)
        start = next(a for a in self.charter.approvals() if a["kind"] == "task.start" and a["status"] == "pending")
        await self.relay.sync()
        message_id, approve, _ = self.buttons(start["id"])
        await self.receive(press(CHAT, USER, message_id, approve))
        self.assertEqual(self.approval(start["id"])["decided_by"], PHONE)
        await self.wait_for(lambda: any(a["kind"] == "task.merge" and a["status"] == "pending"
                                        for a in self.charter.approvals()))
        merge = next(a for a in self.charter.approvals() if a["kind"] == "task.merge" and a["status"] == "pending")
        # The run removes its worktree (in a thread) after filing the review: wait for its end, so the branch is free.
        await self.wait_for(lambda: self.runs.snapshots[merge["payload"]["run_id"]].get("status") != "running")
        await self.relay.sync()
        return merge, self.fake.sent("sendMessage")[-1]

    async def test_a_merge_from_the_phone_goes_through_resolve_and_its_sha_check(self):
        merge, sent = await self.review_from_the_phone("Log the first change")
        text = sent["text"]
        self.assertIn("change is ready for review", text)
        self.assertIn("1 file changed, +", text)
        self.assertIn("docs/BUILDER_LOG.md", text)
        self.assertIn("Checks: not run (offline test model).", text)
        self.assertIn("Cost: $0.00 of its $1.00 budget.", text)
        self.assertIn(merge["payload"]["sha"][:8], text)
        run = self.runs.snapshots[merge["payload"]["run_id"]]
        diff = next(a["body"] for a in run["artifacts"] if a["kind"] == "diff")
        self.assertIn("+# Builder log", diff)
        for code in ("diff --git", "+++ ", "@@", "# Builder log"):
            self.assertNotIn(code, text, "Never the diff or the code itself.")
        message_id, approve, _ = self.buttons(merge["id"])
        await self.receive(press(CHAT, USER, message_id, approve))
        decided = self.approval(merge["id"])
        self.assertEqual((decided["status"], decided["decided_by"]), ("approved", PHONE))
        self.assertTrue((self.repo / "docs" / "BUILDER_LOG.md").exists(), "Merged into the checked-out branch.")
        await self.wait_for(lambda: run.get("merge", {}).get("status") == "merged")
        self.assertIn("Merged from your phone", self.fake.sent("editMessageText")[-1]["text"])

        # The next change's branch moves after it reached the phone: the merge re-validates the exact commit.
        merge, _ = await self.review_from_the_phone("Log a second change")
        branch = merge["payload"]["branch"]
        # The review is filed before the run lets go of its worktree; checking the branch out waits for that.
        await self.wait_for(lambda: f"[{branch}]" not in git(self.repo, "worktree", "list"))
        git(self.repo, "checkout", "-q", branch)
        (self.repo / "docs" / "SNEAKY.md").write_text("not what was reviewed\n")
        git(self.repo, "add", "-A")
        git(self.repo, "commit", "-qm", "sneaky")
        git(self.repo, "checkout", "-q", "main")
        before = git(self.repo, "rev-parse", "HEAD")
        message_id, approve, _ = self.buttons(merge["id"])
        await self.receive(press(CHAT, USER, message_id, approve))
        failed = self.approval(merge["id"])
        self.assertEqual((failed["status"], failed["decided_by"]), ("failed", PHONE))
        self.assertIn("changed after you reviewed it", failed["error"])
        self.assertEqual(git(self.repo, "rev-parse", "HEAD"), before, "Nothing was merged.")
        self.assertFalse((self.repo / "docs" / "SNEAKY.md").exists())
        edit = self.fake.sent("editMessageText")[-1]
        self.assertIn("Couldn't be done", edit["text"])
        self.assertIn("changed after you reviewed it", edit["text"])


class TokenTests(RelayTestCase):
    async def test_the_token_never_reaches_logs_files_or_child_environments(self):
        lookups = []

        def lookup():
            lookups.append(1)
            return TOKEN

        dead = []

        def transport(token):
            dead.append(UrlTransport(token, root="http://127.0.0.1:9"))  # the real request, to nothing
            return dead[-1]

        self.relay = self.make_relay(token_lookup=lookup, make_transport=transport)
        records = []
        handler = logging.Handler(logging.DEBUG)
        handler.emit = lambda record: records.append(handler.format(record))
        root = logging.getLogger()
        level = root.level
        root.addHandler(handler)
        root.setLevel(logging.DEBUG)
        try:
            await self.relay.handle({"type": "phone", "action": "pair"})  # the Keychain, then getMe: refused at once
            self.assertEqual(len(lookups), 1)
            self.assertIn("Telegram couldn't be reached", self.relay.problem)
            self.pair()
            self.propose_contractor()
            await self.relay.sync()  # sendMessage fails the same way
            with self.assertRaises(TelegramError) as raised:
                await self.relay.poll_once(0)
        finally:
            root.removeHandler(handler)
            root.setLevel(level)
        self.assertIn("Connection refused", str(raised.exception), "A real request, refused by the dead address.")
        self.assertTrue(any("a message didn't go" in line for line in records))
        texts = ["\n".join(records), str(raised.exception), self.relay.problem, repr(dead[0]),
                 json.dumps(self.relay.snapshot()), json.dumps(self.published)]
        texts += [path.read_text(errors="replace") for path in self.home.rglob("*") if path.is_file()]
        for text in texts:
            self.assertNotIn(TOKEN, text)
            self.assertNotIn(TOKEN.split(":")[1], text)
        self.assertNotIn(TOKEN, "".join(os.environ.values()), "Child processes inherit nothing of it.")
        inherited = subprocess.run(["/usr/bin/env"], capture_output=True, text=True).stdout
        self.assertNotIn(TOKEN, inherited)
        # The lookup: `security` alone, for that one item, with none of this process's environment.
        seen = {}

        def run(argv, **options):
            seen.update(argv=argv, env=options.get("env"))
            return subprocess.CompletedProcess(argv, 0, TOKEN + "\n", "")

        self.assertEqual(keychain_token(run, platform="darwin"), TOKEN)
        self.assertEqual(seen["argv"], [SECURITY, "find-generic-password", "-s", "agora-telegram-bot", "-w"])
        self.assertEqual(seen["env"], {"PATH": "/usr/bin:/bin"})
        self.assertIsNone(keychain_token(lambda argv, **o: subprocess.CompletedProcess(argv, 44, "", "not found"),
                                         platform="darwin"))
        # On Linux: secret-tool, with only PATH and the session bus that reaches the keyring.
        session = {"DBUS_SESSION_BUS_ADDRESS": "unix:path=/run/user/1000/bus", "XDG_RUNTIME_DIR": "/run/user/1000"}
        with mock.patch.dict(os.environ, session):
            self.assertEqual(keychain_token(run, platform="linux"), TOKEN)
        self.assertEqual(seen["argv"], ["/usr/bin/secret-tool", "lookup", "service", "agora-telegram-bot"])
        self.assertEqual(seen["env"], {"PATH": "/usr/bin:/bin", **session})
        self.assertIsNone(keychain_token(lambda argv, **o: subprocess.CompletedProcess(argv, 1, "", ""),
                                         platform="linux"))
        self.assertEqual(store_command("darwin"), "security add-generic-password -s agora-telegram-bot -a agora -w")
        self.assertEqual(store_command("linux"),
                         "secret-tool store --label='Hyprtown Telegram bot' service agora-telegram-bot account agora")
        with self.assertRaises(ValueError):
            UrlTransport(TOKEN, root="https://example.com")  # only api.telegram.org, or a dead local address


class PollLogTests(RelayTestCase):
    async def test_the_poller_logs_one_line_when_it_starts_failing_and_one_when_it_works(self):
        """DECISIONS 271: a poll that stalls, is refused once while Telegram still holds it, then works, logs nothing
        (11,372 lines of 18,025 by 18 Oct); a minute of failures logs one line with the reason, never the token, and
        nothing per retry; working again logs one."""
        with self.assertLogs("agora", "INFO") as logs:
            self.relay._reading_failed(TelegramError("Telegram's answer stalled"))
            self.clock.now += 10
            self.relay._reading_failed(TelegramError("Conflict: terminated by other getUpdates request", 409))
            self.clock.now += 4
            self.relay._reading_works()
            for _ in range(8):
                self.relay._reading_failed(TelegramError(f"Telegram couldn't be reached (/bot{TOKEN}/getUpdates)"))
                self.clock.now += 30
            self.relay._reading_works()
            self.relay._reading_works()
        lines = [record.getMessage() for record in logs.records]
        self.assertEqual(len(lines), 2, lines)
        self.assertIn("is failing (Telegram couldn't be reached", lines[0])
        self.assertIn("works again (it failed for about 4 min)", lines[1])
        self.assertNotIn(TOKEN.split(":")[1], "\n".join(lines))
        with self.assertLogs("agora", "INFO") as logs:
            self.relay._reading_failed(TelegramError("Unauthorized", 401))  # nothing polls after it: said at once
        self.assertIn("is failing (401: Unauthorized)", logs.records[0].getMessage())


class PresenceTests(RelayTestCase):
    async def test_present_in_the_world_nothing_goes_to_the_phone(self):
        self.pair()
        self.relay.worlds_changed(1)
        self.relay.presence(3)  # the user is in the world
        first = self.propose_contractor("Coach")
        await self.relay.sync()
        self.assertEqual(self.fake.sent("sendMessage"), [], "Present: the couriers bring it in the world.")
        self.assertEqual(self.relay.notify("correspondent", "Mail from the bank", "Looks important."), "present")
        self.relay.presence(11 * 60)  # idle past the default ten minutes
        self.assertTrue(self.relay.away())
        await self.relay.sync()
        await self.relay.sync()
        self.assertEqual([first["id"]], list(self.relay.records), "Away: sent, once.")
        self.relay.presence(0)  # back
        second = self.propose_contractor("Scout")
        await self.relay.sync()
        self.assertNotIn(second["id"], self.relay.records)
        self.relay.worlds_changed(0)  # the world closed: away at once
        await self.relay.sync()
        self.assertIn(second["id"], self.relay.records)
        # Notices: sent while away; held in quiet hours unless urgent.
        self.assertEqual(self.relay.notify("correspondent", "Mail from the bank", "Looks important."), "queued")
        await self.relay.flush()
        self.assertIn("<b>Mailman:</b> Mail from the bank", self.fake.sent("sendMessage")[-1]["text"])
        self.relay.change_settings({"quiet_hours": {"start": "00:00", "end": "23:59"}})
        self.relay.clock.now = self.relay.clock.now - self.relay.clock.now % 86400 + 3600 * 12  # noon UTC: quiet anywhere
        self.assertTrue(self.relay.quiet())
        self.assertEqual(self.relay.notify("correspondent", "A newsletter", ""), "held")
        self.assertEqual(self.relay.notify("correspondent", "The bank, again", "", urgent=True), "queued")
        self.assertEqual(self.relay.notify("nobody", "x", ""), "refused")
        # The charter decides: "ask" isn't "allow", so nothing goes.
        self.charter.get("genesis").grants["user.notify"] = "ask"
        third = self.propose_contractor("Ranger")
        await self.relay.sync()
        self.assertNotIn(third["id"], self.relay.records)
        self.assertEqual(self.relay.notify("correspondent", "More mail", ""), "off")
        self.assertEqual(self.relay.snapshot()["state"], "off")


class OrgLineTests(unittest.TestCase):
    def test_the_phone_line_is_pinned_in_code_to_the_top_of_the_org_chart(self):
        from agora_sidecar import charter, relay
        self.assertEqual(relay.MESSENGER, charter.RIGHT_HAND)
        # The chart's own validation puts the same contractor alone at the top, so editing the chart can't move it.
        self.assertEqual([cid for cid, boss in Charter().org.items() if boss == charter.ROOT], [relay.MESSENGER])


class RecordingPart:
    """A part of the phone line that records what it is told."""
    key, order = "dummy", 50

    def __init__(self):
        self.texts, self.presses, self.ticks, self.forgot, self.count = [], [], 0, 0, 0
        self.loaded = None
        self.started = asyncio.Event()
        self.cancelled = False
        self.broken = False

    def load(self, saved):
        self.loaded = saved
        self.count = saved.get("count", 0)

    def dump(self):
        return {"count": self.count}

    def snapshot(self):
        return {"count": self.count}

    async def tick(self):
        self.ticks += 1
        if self.broken:
            raise RuntimeError("boom")

    async def run(self):
        self.started.set()
        try:
            await asyncio.Event().wait()
        except asyncio.CancelledError:
            self.cancelled = True
            raise

    async def on_message(self, message, text):
        self.texts.append(text)
        return text.startswith("hey")

    async def on_press(self, query, data, callback_id):
        self.presses.append(data)
        return data.startswith("d:")

    def forget_chat(self):
        self.forgot += 1


class PartTests(RelayTestCase):
    async def asyncSetUp(self):
        await super().asyncSetUp()
        self.part = RecordingPart()
        self.relay.add_part(self.part)

    def answers(self):
        return [params["text"] for params in self.fake.sent("answerCallbackQuery")]

    async def test_a_part_hears_the_paired_chat_only(self):
        await self.receive(message(CHAT, USER, "hey before pairing"))
        self.pair()
        await self.receive(message(777, 777, "hey from a stranger"))
        await self.receive(message(CHAT, USER, "hey Genesis"))
        self.assertEqual(self.part.texts, ["hey Genesis"])
        self.assertEqual(self.fake.sent("sendMessage"), [], "Handled by the part: the relay says nothing.")
        await self.receive(message(CHAT, USER, "/help"))  # not the part's: the relay's own reply
        self.assertEqual(self.part.texts[-1], "/help")
        self.assertEqual(len(self.fake.sent("sendMessage")), 1)
        self.charter.get("genesis").grants["user.notify"] = "ask"
        await self.receive(message(CHAT, USER, "hey again"))
        self.assertEqual(self.part.texts, ["hey Genesis", "/help"], "Never while Genesis may not message the phone.")

    async def test_a_part_hears_unknown_presses_but_never_an_approvals(self):
        self.pair()
        await self.receive(press(777, 777, 1, "d:1"))
        await self.receive(press(CHAT, USER, 1, "d:1", "cb1"))
        await self.receive(press(CHAT, USER, 1, "x:1", "cb2"))
        await self.receive(press(CHAT, USER, 1, "y:apr_1234abcd:" + "a" * 16, "cb3"))
        await self.receive(press(CHAT, USER, 1, "n:apr_1234abcd:" + "a" * 16, "cb4"))
        self.assertEqual(self.part.presses, ["d:1", "x:1"])
        self.assertEqual(self.answers(), ["That button isn't one of Genesis'.", "These buttons are out of date.",
                                          "These buttons are out of date."])

    async def test_parts_are_ticked_started_stopped_saved_shown_and_told_of_unpairing(self):
        self.part.broken = True
        with self.assertLogs("agora", "ERROR"):
            await self.relay.tick()
        self.assertEqual(self.part.ticks, 1)
        self.relay.start()
        await asyncio.wait_for(self.part.started.wait(), 2)
        late = RecordingPart()
        late.key = "late"
        self.relay.add_part(late)
        await asyncio.wait_for(late.started.wait(), 2)
        await self.relay.stop()
        self.assertTrue(self.part.cancelled and late.cancelled)
        # Its record round-trips through telegram.json, and the phone's snapshot shows it.
        self.assertEqual(self.part.loaded, {})
        self.part.count = 3
        self.pair()
        self.relay.save()
        self.assertEqual(json.loads((self.home / "telegram.json").read_text())["dummy"], {"count": 3})
        self.assertEqual(self.relay.snapshot()["dummy"], {"count": 3})
        again = RecordingPart()
        self.make_relay(transport=self.fake).add_part(again)
        self.assertEqual(again.count, 3)
        # Unpaired, or paired anew: every part forgets the chat.
        await self.relay.unpair()
        self.assertEqual(self.part.forgot, 1)
        await self.relay.handle({"type": "phone", "action": "pair"})
        code = self.relay.snapshot()["pairing"]["code"]
        await self.receive(message(CHAT, USER, f"/pair {code}"))
        self.assertIsNotNone(self.relay.chat)
        self.assertEqual(self.part.forgot, 2)

    async def test_while_texting_from_the_phone_requests_reach_it(self):
        self.pair()
        self.relay.worlds_changed(1)
        self.relay.presence(3)  # a world is open and in use
        first = self.propose_contractor("Coach")
        await self.relay.sync()
        self.assertNotIn(first["id"], self.relay.records)
        self.relay.phone_text_at = self.clock.now
        self.relay.phone_active_until = self.clock.now + 1200
        self.assertTrue(self.relay.phone_active() and self.relay.away())
        await self.relay.sync()
        self.assertIn(first["id"], self.relay.records, "Texting from the phone: it goes to the phone.")
        # Quiet hours don't hold what the user is waiting for while they text.
        self.relay.change_settings({"quiet_hours": {"start": "00:00", "end": "23:59"}})
        self.clock.now = self.clock.now - self.clock.now % 86400 + 3600 * 12
        self.relay.phone_text_at = self.clock.now
        self.relay.phone_active_until = self.clock.now + 1200
        self.relay.last_input = self.clock.now - 3
        self.assertTrue(self.relay.quiet() and not self.relay.hushed())
        second = self.propose_contractor("Scout")
        await self.relay.sync()
        self.assertIn(second["id"], self.relay.records)
        self.assertEqual(self.relay.notify("correspondent", "A newsletter", ""), "queued")
        # Touching the world ends the window; without it, quiet hours hold requests again.
        self.clock.now += 60
        self.relay.presence(0)
        self.assertFalse(self.relay.phone_active())
        self.relay.worlds_changed(0)
        self.assertTrue(self.relay.hushed())
        third = self.propose_contractor("Ranger")
        await self.relay.sync()
        self.assertNotIn(third["id"], self.relay.records)

    async def test_model_written_text_is_marked_escaped_and_never_a_strange_link(self):
        self.assertEqual(defang("<b>bold</b> & co"), "&lt;b&gt;bold&lt;/b&gt; &amp; co")
        self.assertEqual(defang("see https://evil.example/x now"), "see <code>https://evil.example/x</code> now")
        self.assertEqual(defang("log in at evil.example/login."), "log in at <code>evil.example/login.</code>")
        self.assertEqual(defang("https://github.com/x"), "https://github.com/x")
        self.assertEqual(defang("https://github.com@evil.example/"), "<code>https://github.com@evil.example/</code>")
        self.assertEqual(defang("http://10.0.0.1/a?b=<c>"), "<code>http://10.0.0.1/a?b=</code>&lt;c&gt;")
        self.assertEqual(quoted("Builder asks", "Which <b>colour</b>?\nRed & blue", 280),
                         "<i>Builder asks (written by the model):</i> Which &lt;b&gt;colour&lt;/b&gt;?\nRed &amp; blue")
        self.pair()
        self.assertEqual(self.relay.notify("builder", "Stopped: a task", "It failed.", note="Odd: <b>x</b> & y"),
                         "queued")
        await self.relay.flush()
        text = self.fake.sent("sendMessage")[-1]["text"]
        self.assertIn("It failed.\n<i>Genesis' note (written by the model):</i> Odd: &lt;b&gt;x&lt;/b&gt; &amp; y\n",
                      text)
        self.assertNotIn("&amp;lt;", text)

    async def test_titles_briefs_summaries_and_notices_never_carry_a_strange_link(self):
        # Every field here was written by a model: Genesis' ask_builder brief, the lead's title and summary, a run's
        # title inside a notice. Telegram makes bare domains links on its own, so each is defanged and labelled.
        hostile = "see evil.example/login"
        start = {"id": "apr_1", "kind": "task.start", "requested_by": "builder", "payload": {
            "title": f"Lamps, {hostile}", "brief": f"Brighter lamps; {hostile}", "budget_usd": 1.0,
            "asked_by": "genesis", "continues": {"title": f"Old {hostile}"}}}
        text = self.relay.compose(start)
        self.assertNotIn(hostile, text)
        self.assertEqual(text.count("<code>evil.example/login</code>"), 3)
        self.assertIn("<i>Genesis' brief (written by the model):</i> Brighter lamps; see <code>", text)
        own = {**start, "payload": {**start["payload"], "asked_by": ""}}
        self.assertIn("<i>Mason's brief (written by the model):</i>", self.relay.compose(own))
        merge = {"id": "apr_2", "kind": "task.merge", "requested_by": "builder", "payload": {
            "title": f"Lamps, {hostile}", "summary": f"Done; {hostile}", "sha": "abcdef12", "run_id": "run_x",
            "stat": {"files": ["scripts/world.gd"], "added": 1, "removed": 0}, "checks": {},
            # The server's sentence about a changed test quotes the test's own words (DECISIONS 163).
            "tests_changed": [f"Builder changed the test “<b>{hostile}</b>” in nordic_test.gd: it used to check `a`, "
                              "now it checks `b`."]}}
        text = self.relay.compose(merge)
        self.assertIn("<b>It changes what an existing test checks:</b>\n• Builder changed the test “&lt;b&gt;see "
                      "<code>evil.example/login</code>&lt;/b&gt;” in nordic_test.gd", text)
        self.assertNotIn(hostile, text)
        self.assertIn("<i>Mason's summary (written by the model):</i> Done; see <code>evil.example/login</code>",
                      text)
        notice = {"source": "genesis", "title": f"Builder seems stuck: {hostile}", "body": f"Stopped: {hostile}",
                  "note": ""}
        self.assertNotIn(hostile, self.relay.notice_text(notice))
        self.assertIn("https://github.com/x", self.relay.notice_text({**notice, "body": "https://github.com/x"}),
                      "A known host stays a link.")


if __name__ == "__main__":
    unittest.main()
