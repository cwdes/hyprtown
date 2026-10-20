"""The morning brief (brief.py): when it goes (once a local day, at the user's time, waiting through quiet hours,
catching up after a sleep until its deadline, never twice across a restart) and what it says (records only, escaped,
a question's askers but never its text). No model, no network, no Keychain:
Telegram is the in-memory stand-in and every record is a fixture in a throwaway AGORA_HOME."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path
from types import SimpleNamespace

os.environ.setdefault("AGORA_HOME", tempfile.gettempdir())  # replaced per test, before anything reads it

from agora_sidecar.away import iso
from agora_sidecar.brief import MAX_CHARS, Brief, changed, deadline_of, settings_of
from agora_sidecar.charter import Charter
from agora_sidecar.relay import Relay
from agora_sidecar.telegram import FakeTelegram, TelegramError

CHAT, USER = 5551, 5551
DAY = datetime(2026, 10, 1)  # local, naive: the brief reads local time


def local(hour: int, minute: int = 0, days: int = 0) -> float:
    return (DAY + timedelta(days=days, hours=hour, minutes=minute)).timestamp()


class Clock:
    def __init__(self):
        self.now = local(6)

    def __call__(self):
        return self.now


class Stub:
    """Anything with the few methods the brief reads."""
    def __init__(self, **methods):
        for name, value in methods.items():
            setattr(self, name, value)


class BriefTestCase(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        self.home = Path(home.name)
        self.charter = Charter()
        self.clock = Clock()
        self.fake = FakeTelegram()
        self.approvals: list[dict] = []
        self.inbox: list[dict] = []
        self.mail_status = {"state": "ready", "checked_at": iso(datetime.fromtimestamp(local(7, 55), timezone.utc)),
                            "detail": "", "paused": False, "sample": False}
        self.questions: list[dict] = []
        self.jobs: list[dict] = []
        self.repo: dict | None = None
        self.folder = self.home / "runs"
        self.folder.mkdir()
        self.runs = SimpleNamespace(snapshots={}, folder=self.folder)
        self.relay, self.brief = self.make()

    def make(self):
        async def publish(_payload):
            pass

        relay = Relay(self.charter, None, False, publish, clock=self.clock, transport=self.fake)
        relay.chat = {"id": CHAT, "user": USER, "name": "Owner", "paired_at": "2026-09-30T10:00:00+00:00"}
        brief = Brief(relay, runs=self.runs, charter=Stub(approvals=lambda: self.approvals),
                      mail=Stub(status=lambda: self.mail_status, inbox=lambda days=7: self.inbox),
                      repo_status=lambda: self.repo, waiting_questions=lambda: self.questions,
                      jobs=lambda: self.jobs)
        relay.add_part(brief)
        return relay, brief

    def sent(self) -> list[str]:
        return [message["text"] for message in self.fake.sent("sendMessage")]

    def at(self, hour: int, minute: int = 0, days: int = 0) -> datetime:
        self.clock.now = local(hour, minute, days)
        return datetime.fromtimestamp(self.clock.now)


class SettingsTests(unittest.TestCase):
    def test_settings_are_normalized(self):
        self.assertEqual(settings_of(None), {"on": True, "at": "08:00"})
        self.assertEqual(settings_of({"on": "yes", "at": "25:00"}), {"on": True, "at": "08:00"})
        self.assertEqual(changed({"on": True, "at": "08:00"}, {"at": "07:00"}), {"on": True, "at": "07:00"})
        self.assertEqual(changed({"on": True, "at": "07:00"}, {"on": False, "at": "7am"}), {"on": False, "at": "07:00"})
        self.assertEqual(changed({"on": False, "at": "07:00"}, "on"), {"on": False, "at": "07:00"})
        self.assertEqual(str(deadline_of(datetime(2026, 1, 1, 8).time())), "12:00:00")
        self.assertEqual(str(deadline_of(datetime(2026, 1, 1, 10, 30).time())), "12:30:00")
        self.assertEqual(str(deadline_of(datetime(2026, 1, 1, 23).time())), "23:59:59.999999", "the day's end")


class WhenTests(BriefTestCase):
    def test_due_over_times_quiet_hours_and_the_phone(self):
        brief, relay = self.brief, self.relay
        self.assertEqual(brief.due(self.at(7, 59)), "", "not before its time")
        self.assertEqual(brief.due(self.at(8)), "send")
        self.assertEqual(brief.due(self.at(11, 59)), "send", "a Mac that slept through eight catches up before noon")
        self.assertEqual(brief.due(self.at(12)), "skip")
        relay.change_settings({"brief": {"on": False}})
        self.assertEqual(brief.due(self.at(8, 30)), "", "off")
        relay.change_settings({"brief": {"on": True, "at": "10:30"}})
        self.assertEqual(brief.due(self.at(12, 15)), "send", "a late time has two hours, past noon")
        self.assertEqual(brief.due(self.at(12, 30)), "skip")
        relay.change_settings({"brief": {"at": "08:00"}, "quiet_hours": {"start": "22:00", "end": "09:00"}})
        self.assertEqual(brief.due(self.at(8, 30)), "wait", "quiet hours hold it")
        relay.phone_text_at, relay.phone_active_until = self.clock.now, self.clock.now + 1200
        self.assertEqual(brief.due(self.at(8, 31)), "send", "unless the user is texting Genesis right then")
        relay.phone_active_until = 0.0
        self.assertEqual(brief.due(self.at(9)), "send", "and it goes when they end")
        relay.chat = None
        self.assertEqual(brief.due(self.at(9, 30)), "wait", "no phone paired yet: it waits")
        self.assertEqual(brief.due(self.at(12)), "skip")
        self.assertEqual(brief.skip_reason(), "unpaired")
        brief.last_date = DAY.date().isoformat()
        self.assertEqual(brief.due(self.at(9, 30)), "", "once a day")

    async def test_skips_say_why(self):
        self.relay.change_settings({"quiet_hours": {"start": "22:00", "end": "12:30"}})
        self.at(11)
        await self.relay.tick()
        self.assertEqual(self.sent(), [], "quiet hours through the morning")
        self.at(12)
        await self.relay.tick()
        self.assertEqual((self.brief.last_date, self.brief.skipped), ("2026-10-01", "quiet"))
        self.relay.change_settings({"quiet_hours": None})
        self.at(13, days=1)  # the Mac slept through the second morning
        await self.relay.tick()
        self.assertEqual((self.brief.last_date, self.brief.skipped), ("2026-10-02", "late"))
        self.assertEqual(self.sent(), [])
        self.assertEqual(self.relay.snapshot()["brief"],
                         {"on": True, "at": "08:00", "last_date": "2026-10-02", "skipped": "late"})

    async def test_nothing_goes_unless_the_charter_lets_genesis_message_the_phone(self):
        self.charter.get("genesis").grants["user.notify"] = "ask"
        self.assertIsNone(self.relay.messenger())
        for hour in (8, 11):
            self.at(hour)
            await self.relay.tick()
        self.assertEqual(self.sent(), [], "no user.notify: no brief, paired or not")
        self.at(12)
        await self.relay.tick()
        self.assertEqual((self.brief.last_date, self.brief.skipped), ("2026-10-01", "off"))
        self.assertEqual(self.sent(), [])

    async def test_once_a_day_and_never_twice_across_a_restart(self):
        self.at(8)
        await self.relay.tick()
        await self.relay.tick()
        self.assertEqual(len(self.sent()), 1)
        self.assertTrue(self.sent()[0].startswith("<b>Good morning."))
        self.assertEqual(self.relay.last["text"], "Morning brief")
        saved = json.loads((self.home / "telegram.json").read_text())["brief"]
        self.assertEqual(saved["last_date"], "2026-10-01")
        # A restart: a new relay and brief read the record and send nothing more today.
        relay, brief = self.make()
        self.assertEqual(brief.last_date, "2026-10-01")
        self.at(9)
        await relay.tick()
        self.assertEqual(len(self.sent()), 1)
        self.at(8, days=1)
        await relay.tick()
        self.assertEqual(len(self.sent()), 2, "the next day it goes again")

    async def test_a_failed_delivery_stays_due(self):
        self.fake.fail("sendMessage", TelegramError("Telegram can't be reached"))
        self.at(8)
        await self.relay.tick()
        self.assertEqual(self.brief.last_date, "")
        self.assertIn("can't be reached", self.relay.problem)
        self.fake.fail("sendMessage", None)
        self.at(8, 1)
        await self.relay.tick()
        self.assertEqual(len(self.sent()), 2, "tried again (the stand-in records the failed try too)")
        self.assertEqual(self.brief.last_date, "2026-10-01")
        await self.relay.tick()
        self.assertEqual(len(self.sent()), 2)

    async def test_a_late_time_still_has_its_minute(self):
        self.relay.change_settings({"brief": {"at": "23:59"}})
        self.assertEqual(self.brief.due(self.at(23, 59)), "send", "a brief at 23:59 isn't skipped at its own time")
        self.relay.change_settings({"quiet_hours": {"start": "22:00", "end": "07:00"}})
        self.assertEqual(self.brief.skip_reason(), "quiet")
        self.relay.change_settings({"quiet_hours": None})
        self.assertEqual(self.brief.skip_reason(), "late")

    async def test_a_failed_delivery_waits_a_minute_before_trying_again(self):
        self.fake.fail("sendMessage", TelegramError("Telegram can't be reached"))
        self.at(8)
        await self.relay.tick()
        self.fake.fail("sendMessage", None)
        self.clock.now += 30
        await self.relay.tick()
        self.assertEqual(len(self.sent()), 1, "not set out and tried again on every check")
        self.clock.now += 30
        await self.relay.tick()
        self.assertEqual(len(self.sent()), 2)
        self.assertEqual(self.brief.last_date, "2026-10-01")

    async def test_never_twice_when_its_record_cannot_be_written(self):
        """Telegram took it, then writing telegram.json failed: the brief must not go again on the next check."""
        self.at(8)
        save = self.relay.save

        def broken():
            raise OSError("disk full")
        self.relay.save = broken
        await self.relay.tick()  # the relay logs the part's failure and carries on
        self.relay.save = save
        self.assertEqual(len(self.sent()), 1)
        for minute in (1, 2, 3):
            self.at(8, minute)
            await self.relay.tick()
        self.assertEqual(len(self.sent()), 1)

    async def test_sent_whatever_the_presence(self):
        self.relay.worlds_changed(1)  # a world is open and the user is in it
        self.assertFalse(self.relay.away())
        self.at(8)
        await self.relay.tick()
        self.assertEqual(len(self.sent()), 1)


class ContentTests(BriefTestCase):
    def logged(self, run_id: str, title: str, timed: list) -> None:
        snapshot = {"id": run_id, "contractor_id": "builder", "title": title, "source": "task", "status": "running"}
        with (self.folder / f"{run_id}.jsonl").open("w") as handle:
            for seq, (hours, event) in enumerate(timed, 1):
                when = iso(datetime.fromtimestamp(local(hours), timezone.utc))
                handle.write(json.dumps({"seq": seq, "at": when, **event}) + "\n")
                snapshot["updated_at"] = when
                if event["type"] == "run.finished":
                    snapshot["status"], snapshot["detail"] = event["status"], event.get("detail", "")
        self.runs.snapshots[run_id] = snapshot

    def utc(self, hours: float, days: int = 0) -> str:
        return iso(datetime.fromtimestamp(local(0, days=days) + hours * 3600, timezone.utc))

    def fixtures(self):
        self.logged("run_lamps", "Brighter plaza lamps", [
            (-2, {"type": "run.started"}), (1, {"type": "run.usage", "usage": {"spent_usd": 1.2}}),
            (2, {"type": "run.review", "review": {"sha": "abc"}}), (2.1, {"type": "run.finished", "status": "completed"})])
        self.logged("run_basin", "Fountain basin", [
            (-1, {"type": "run.started"}), (3, {"type": "run.merge", "merge": {"status": "merged", "baking": False,
                                                                               "baked": True}})])
        self.logged("run_broke", "Broken thing", [
            (-1, {"type": "run.started"}), (4, {"type": "run.finished", "status": "failed", "detail": "no"})])
        self.approvals = [
            {"id": "apr_1", "kind": "task.merge", "requested_by": "builder", "status": "pending",
             "requested_at": self.utc(2.2), "summary": "Merge “Brighter plaza lamps”", "payload": {"run_id": "run_lamps"}},
            {"id": "apr_2", "kind": "task.start", "requested_by": "builder", "status": "pending",
             "requested_at": self.utc(3), "summary": "Start work: <script>", "payload": {}},
            {"id": "apr_3", "kind": "task.start", "requested_by": "builder", "status": "rejected",
             "requested_at": self.utc(1), "summary": "Start work: Old", "payload": {}}]
        self.questions = [{"id": "q_1", "asker": "builder", "status": "with_you",
                           "text": "SECRET-QUESTION should the lamps be warm?", "options": ["SECRET-OPTION"]}]
        self.inbox = [
            {"uid": 1, "from": "Alice", "subject": "Lunch Thursday?", "category": "important",
             "received_at": self.utc(6.5)},
            {"uid": 2, "from": "Mallory evil.example", "subject": "<b>Urgent</b> sign in at https://evil.example/login",
             "category": "important", "received_at": self.utc(7)},
            {"uid": 3, "from": "Old", "subject": "Yesterday's", "category": "important", "received_at": self.utc(-5)},
            {"uid": 4, "from": "Shop", "subject": "Sale", "category": "promotions", "received_at": self.utc(7)}]
        self.repo = {"type": "repo", "state": "ready", "branch": "main", "ahead": 2, "behind": 0,
                     "fetched_at": self.utc(7.5), "sample": False}

    async def test_what_it_says_from_records(self):
        self.fixtures()
        self.at(8)
        await self.relay.tick()
        [text] = self.sent()
        lines = text.split("\n")
        self.assertEqual(lines[0], "<b>Good morning. Here's where things stand:</b>")
        self.assertIn("Waiting for you: 2 — Mason: Merge “Brighter plaza lamps” · Mason: Start work: &lt;script&gt;",
                      text)
        self.assertIn("Questions waiting for your answer: 1 (from Mason;", text)
        self.assertNotIn("SECRET", text, "a question's text and options never reach the brief")
        work = next(line for line in lines if line.startswith("Mason: "))
        self.assertIn("finished “Brighter plaza lamps” (waiting for your review)", work)
        self.assertIn("merged “Fountain basin”", work)
        self.assertIn("1 stopped", work)
        self.assertIn("Mail: 2 important today — Alice (Lunch Thursday?)", text)
        self.assertNotIn("Yesterday's", text)
        self.assertNotIn("<b>Urgent", text, "a subject is escaped")
        self.assertIn("&lt;b&gt;Urgent&lt;/b&gt;", text)
        self.assertIn("<code>https://evil.example/login</code>", text, "an unknown link is unclickable")
        self.assertIn("<code>evil.example</code>", text)
        self.assertIn("GitHub: main is 2 commits ahead of GitHub (not published), as of 07:30", text)
        self.assertIn("Spent since this time yesterday: $1.20 (tasks $1.20)", text)
        self.assertEqual(lines[-1], "— Genesis")
        self.assertLessEqual(len(text), MAX_CHARS)

    def test_jobs_one_per_request(self):
        """As the coming-back page groups them (away.job_rows): attempts folded, a private lane's without its title, and
        a job's own runs not told again among the tasks."""
        self.fixtures()
        def job(job_id, agent, title, hours, state="done", **more):
            return {"id": job_id, "agent_id": agent, "title": title, "state": state, "created_at": self.utc(hours),
                    "finished_at": self.utc(hours + 0.5), "line": "Done", "outcome": {"found": "Dark now."},
                    "runs": [{"n": 1, "ref": f"run_{job_id}", "status": "completed", "started_at": self.utc(hours)}],
                    **more}
        self.jobs = [job("jb_1", "builder", "Make the office darker", 1, "stuck"),
                     job("jb_2", "builder", "Make the office darker (retry)", 2,
                         runs=[{"n": 1, "ref": "run_lamps", "status": "completed", "started_at": self.utc(2)}]),
                     job("jb_3", "lab", "SECRET-TITLE of the Lab", 3, private=True),
                     job("jb_4", "genesis", "SECRET-ACROSS with a Lab step", 4,
                         steps=[{"n": 1, "agent": "lab", "private": True}])]
        text = self.brief.compose(self.at(8))
        self.assertIn("Jobs: 3 — Genesis: a job across agents with a step on the data project done · Analyst: a job on "
                      "the data project done · Mason: “Make the office darker (retry)” done (2 tries)", text)
        self.assertNotIn("SECRET", text)
        runs = next(line for line in text.split("\n") if line.startswith("Mason: "))  # the Mason's runs of no job
        self.assertIn("merged “Fountain basin”", runs)
        self.assertNotIn("Brighter plaza lamps", runs, "its run is told with its job")

    async def test_failed_or_missing_sources(self):
        self.mail_status = {"state": "no_password", "detail": "Gmail refused the password", "checked_at": "", "paused": True}
        self.at(8)
        await self.relay.tick()
        [text] = self.sent()
        self.assertIn("Mail: not read (Gmail refused the password)", text)
        self.assertNotIn("GitHub:", text, "an unknown repository status is left out")
        self.assertNotIn("Waiting for you", text)

    def test_quiet_day_and_bounded_length(self):
        self.mail_status = {"state": "not_set_up", "checked_at": ""}
        now = self.at(8)
        self.assertIn("Nothing new since this time yesterday.", self.brief.compose(now))
        self.approvals = [{"id": f"apr_{n}", "kind": "task.start", "requested_by": "builder", "status": "pending",
                           "requested_at": self.utc(1), "summary": "x" * 500, "payload": {}} for n in range(200)]
        text = self.brief.compose(now)
        self.assertLessEqual(len(text), MAX_CHARS)
        self.assertIn("+197 more", text)

    def test_honest_about_stale_or_sample_sources(self):
        now = self.at(8)
        self.mail_status["checked_at"] = iso(datetime.fromtimestamp(local(23, 10, days=-1), timezone.utc))
        self.assertIn("Mail: not read yet today (last read yesterday 23:10).", self.brief.compose(now),
                      "a mailbox last read last night isn't \"nothing important today\"")
        self.mail_status["checked_at"] = iso(datetime.fromtimestamp(local(7, 55), timezone.utc))
        self.mail_status["sample"] = True
        self.assertIn("Mail: nothing important today, as of 07:55 (a made-up sample mailbox).", self.brief.compose(now))
        self.mail_status = {"state": "not_set_up", "detail": "Write mail.json", "checked_at": "", "paused": True}
        self.assertNotIn("Mail", self.brief.compose(now), "a desk that isn't set up says nothing")
        self.repo = {"type": "repo", "state": "ready", "branch": "main", "ahead": 0, "behind": 1,
                     "fetched_at": self.utc(-2), "sample": False}
        self.assertIn("GitHub: GitHub is 1 commit ahead of your main, as of yesterday 22:00", self.brief.compose(now))
        # The Mason's merges published on their own since the last brief are counted (DECISIONS 272); older ones aren't.
        self.repo = {**self.repo, "behind": 0, "published": [{"at": self.utc(-30), "commits": 9},
                                                             {"at": self.utc(-2), "commits": 2},
                                                             {"at": self.utc(-1), "commits": 1}]}
        self.assertIn("GitHub: 3 commits published on their own; main matches GitHub", self.brief.compose(now))
        self.repo = {**self.repo, "behind": 1, "published": []}
        self.repo["fetch_error"] = "Couldn't reach GitHub: timed out"
        self.assertIn("as of yesterday 22:00; GitHub couldn't be reached since", self.brief.compose(now),
                      "a later check that failed leaves the last known view, and says so")
        self.approvals = [{"id": "apr_9", "kind": "task.start", "requested_by": "builder", "status": "pending",
                           "requested_at": self.utc(1), "summary": "Start work: see evil.example/x", "payload": {}}]
        self.assertIn("Start work: see <code>evil.example/x</code>", self.brief.compose(now),
                      "a title a model wrote can't carry a link")

    def test_the_window_says_where_it_starts(self):
        self.mail_status = {"state": "not_set_up", "checked_at": ""}
        now = self.at(8)
        self.brief.last_at = iso(datetime.fromtimestamp(local(8, days=-1), timezone.utc))
        self.assertIn("Nothing new since the last brief.", self.brief.compose(now))
        self.brief.last_at = iso(datetime.fromtimestamp(local(8, days=-5), timezone.utc))
        self.assertIn("Nothing new since three days ago.", self.brief.compose(now),
                      "the window is at most three days, and says so")

    async def test_no_model_is_called(self):
        """The brief has no agent to call: nothing in it can reach a model, whatever the records hold."""
        self.fixtures()
        self.assertFalse(any(hasattr(self.brief, name) for name in ("agent", "one_shot", "model")))
        self.at(8)
        await self.relay.tick()
        self.assertEqual(len(self.sent()), 1)


class ServerTests(unittest.IsolatedAsyncioTestCase):
    async def test_the_server_adds_the_brief_and_the_world_sets_it(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        from agora_sidecar.server import Sidecar
        sidecar = Sidecar("secret", fake=True)
        self.addAsyncCleanup(self.stop, sidecar)
        brief = next(part for part in sidecar.relay.parts if isinstance(part, Brief))
        # The brief reads the publisher's and the question desk's own snapshots (publish.py, questions.py).
        self.assertEqual(brief.repo_status(), sidecar.publisher.snapshot())
        self.assertEqual(brief.waiting_questions(), sidecar.questions.waiting())
        self.assertEqual(brief.waiting_questions(), [])
        await sidecar.dispatch(None, {"type": "phone", "action": "settings", "brief": {"at": "07:00", "on": "no"}})
        snapshot = sidecar.relay.snapshot()
        self.assertEqual(snapshot["settings"]["brief"], {"on": True, "at": "07:00"})
        self.assertEqual(snapshot["brief"], {"on": True, "at": "07:00", "last_date": "", "skipped": ""})
        self.assertEqual(json.loads((Path(home.name) / "relay.json").read_text())["brief"], {"on": True, "at": "07:00"})

    async def stop(self, sidecar):
        sidecar.heartbeat.cancel()
        await asyncio.gather(sidecar.heartbeat, return_exceptions=True)


if __name__ == "__main__":
    unittest.main()
