"""One notice per thing (presence.py, DECISIONS 256): each find names its subject and class, a newer find about the same
thing replaces the older, a settled subject withdraws its finds (never Missed), opening a subject's page delivers its
finds without settling anything, the first showing is recorded, and a notice the phone never got goes to Missed. A
job's question is a question to the owner, answered on the job's item; a job's end line leads with its answer.

No network and no model; every test has its own throwaway AGORA_HOME."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import os
import tempfile
import unittest
import unittest.mock
from types import SimpleNamespace

os.environ.setdefault("AGORA_HOME", tempfile.gettempdir())  # replaced per test, before anything reads it

from agora_sidecar import jobs as jobs_module
from agora_sidecar.board import Board
from agora_sidecar.board_checks import JobGrader, Verifier
from agora_sidecar.charter import Charter
from agora_sidecar.jobs import Jobs
from agora_sidecar.presence import FIND, OwnerPresence, class_of, subject_of
from agora_sidecar.questions import QuestionError, Questions
from agora_sidecar.relay import Relay as PhoneRelay
from agora_sidecar.telegram import FakeTelegram
from test_board_checks import GOAL, Runs, Scripted, verdict


class Relay:
    """relay.py's away(), status() and notify(), recorded; on_unsent as the server sets it."""

    def __init__(self):
        self.is_away = False
        self.notices = []
        self.on_unsent = None

    def away(self):
        return self.is_away

    def status(self):
        return "paired", ""

    def notify(self, source, title, body, **options):
        if not self.is_away:
            return "present"
        self.notices.append({"source": source, "title": title, **options})
        return "queued"


class Base(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        self.charter = Charter()
        for agent in ("genesis", "builder"):
            self.charter.get(agent).grants[FIND] = "allow"
        self.relay = Relay()
        self.presence = OwnerPresence(self.charter, self.relay)
        self.relay.on_unsent = self.presence.unsent
        self.presence.worlds = 1


class Subjects(Base):
    def test_subject_and_class_come_from_the_record(self):
        self.assertEqual(subject_of({"kind": "approval", "id": "apr_1"}), "card:apr_1")
        self.assertEqual(subject_of({"kind": "run", "id": "run_1"}, "job", "jb_1"), "job:jb_1")
        self.assertEqual(subject_of({"kind": "mail", "id": "m"}, "watch", "w_1"), "")
        self.assertEqual(class_of({"kind": "approval", "id": "a"}, "needs_you"), "decide")
        # A watch the owner asked to be told about walks like needs_you but has nothing to answer: it tells.
        self.assertEqual(class_of({"kind": "approval", "id": "a"}, "needs_you", "watch"), "tell")
        self.assertEqual(class_of(None, "news", given="decide"), "news")

    def test_a_newer_find_replaces_the_older_and_settling_withdraws(self):
        asked = self.presence.find_owner("builder", "The Mason needs you on “Lights”: which lamp?",
                                         {"kind": "job", "id": "jb_1"}, class_="decide")
        news = self.presence.find_owner("genesis", "I gave “Lights” more room.", {"kind": "job", "id": "jb_1"},
                                        urgency="news")
        self.assertEqual((asked["status"], news["status"]), ("coming", "batched"))  # news replaces nothing
        came_back = self.presence.find_owner("builder", "The Mason finished “Lights”: the lamps go off.",
                                             {"kind": "job", "id": "jb_1"}, urgency="normal")
        self.assertEqual((asked["status"], asked["withdrawn_reason"]), ("withdrawn", "replaced"))
        self.assertEqual((came_back["subject"], came_back["class"]), ("job:jb_1", "tell"))
        # A job's end withdraws only what asked for a press: its own came-back line stays.
        self.assertEqual(self.presence.settle("job:jb_1", "ended", only=("decide",)), 0)
        self.assertEqual(came_back["status"], "coming")
        # A card decided anywhere (the charter tells its observers) withdraws its find, missed ones included.
        review = self.presence.find_owner("builder", "My change waits for your review.",
                                          {"kind": "approval", "id": "apr_9"})
        self.presence.missed(review, "in_person")
        self.assertIn(self.presence.approval_changed, self.charter.observers)
        self.presence.approval_changed({"id": "apr_9", "status": "approved"})
        self.assertEqual((review["status"], review["withdrawn_reason"]), ("withdrawn", "decided"))
        self.assertEqual(self.presence.snapshot()["missed"], [])
        shown = self.presence.snapshot()["items"][0]
        self.assertEqual((shown["subject"], shown["class"], shown["status"]), ("card:apr_9", "decide", "withdrawn"))
        self.assertIn("settled elsewhere", self.presence.chat_events("builder")[-1][1]["text"])

    async def test_opening_the_page_delivers_without_settling_and_showing_is_recorded(self):
        find = self.presence.find_owner("builder", "My change waits for your review.",
                                        {"kind": "approval", "id": "apr_2"})
        await self.presence.handle({"type": "find", "action": "previewed", "id": find["id"]})
        self.assertTrue(find["shown_at"])
        self.assertEqual(find["status"], "coming")  # a preview is neither delivered nor missed
        self.assertEqual(self.presence.opened("card:apr_2"), 1)
        self.assertEqual((find["status"], find["how"], find["ack"]), ("delivered", "page", "opened"))
        self.assertEqual(self.presence.opened("card:apr_2"), 0)
        self.assertEqual(self.presence.opened("anything"), 0)

    async def test_a_notice_the_phone_never_got_is_missed_unless_it_settled(self):
        self.relay.is_away = True
        first = self.presence.find_owner("builder", "The Mason finished “Lights”.", {"kind": "job", "id": "jb_3"},
                                         urgency="normal")
        second = self.presence.find_owner("builder", "My change waits for your review.",
                                          {"kind": "approval", "id": "apr_3"})
        self.assertEqual([n["find"] for n in self.relay.notices], [first["id"], second["id"]])
        self.assertEqual(first["status"], "phoned")
        self.presence.approval_changed({"id": "apr_3", "status": "rejected"})
        self.assertEqual(second["status"], "phoned")  # it may still go; if it doesn't, it is withdrawn
        self.presence.unsent(self.relay.notices)  # the owner came back before they went (relay.flush)
        self.assertEqual(first["status"], "missed")
        self.assertEqual((second["status"], second["withdrawn_reason"]), ("withdrawn", "decided"))
        self.assertEqual([m["id"] for m in self.presence.snapshot()["missed"]], [first["id"]])


    def test_a_jobs_question_reaches_the_phone_as_its_own_message_once(self):
        self.relay.is_away = True
        phoned = set()
        self.presence.question_phoned = phoned.__contains__

        def ask(job_id, question_id):
            return self.presence.find_owner("builder", "Mason asks about “Lights”: which lamp?", {"kind": "job",
                                            "id": job_id}, phone={"title": "x", "body": "which lamp?", "by": "question",
                                                                  "question": question_id}, class_="decide")
        asked = ask("jb_4", "q_1")
        self.assertEqual((asked["status"], self.relay.notices), ("pending", []))  # no second text: the question's
        self.presence.carried_by_question({"id": "q_0", "job_id": "jb_4"})  # an older question's message
        self.assertEqual(asked["status"], "pending")
        self.presence.carried_by_question({"id": "q_1", "job_id": "jb_4"})
        self.assertEqual((asked["status"], asked["how"]), ("phoned", "question"))
        # Its message went before the find was filed: phoned at once, not brought again.
        phoned.add("q_2")
        late = ask("jb_5", "q_2")
        self.assertEqual((late["status"], late["how"], self.relay.notices), ("phoned", "question", []))
        # A question that couldn't be filed: the find goes as its own text (no "by").
        plain = self.presence.find_owner("builder", "Mason asks about “Mail”: which?", {"kind": "job", "id": "jb_6"},
                                         class_="decide")
        self.assertEqual((plain["status"], plain["how"]), ("phoned", "queued"))

    async def test_a_jobs_end_leaves_its_merge_cards_notice_and_opened_takes_only_what_the_world_knew(self):
        review = self.presence.find_owner("builder", "My change for “Lights” waits for your review.",
                                          {"kind": "approval", "id": "apr_m"}, source="job", ref="jb_9")
        asked = self.presence.find_owner("builder", "Mason asks about “Lights”: which lamp?",
                                         {"kind": "job", "id": "jb_9"}, class_="decide")
        await Jobs(self.charter, None, None, None, fake=True, presence=self.presence).settled({"id": "jb_9"}, "ended")
        self.assertEqual((asked["status"], asked["withdrawn_reason"]), ("withdrawn", "ended"))
        self.assertEqual(review["status"], "coming", "The card the job filed still waits for you, and so does its notice.")
        came_back = self.presence.find_owner("builder", "Mason finished “Lights”: they're off.",
                                             {"kind": "job", "id": "jb_9"}, urgency="normal")
        self.assertEqual(self.presence.opened("job:jb_9", [asked["id"]]), 0, "Filed after the page drew: still brought.")
        self.assertEqual(came_back["status"], "coming")
        self.assertEqual(self.presence.opened("job:jb_9", [came_back["id"]]), 1)


class PhoneLine(unittest.IsolatedAsyncioTestCase):
    """The relay's own flush (relay.py) with presence's hooks: what never went is missed, what settled isn't sent."""

    async def asyncSetUp(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        self.charter = Charter()
        self.charter.get("builder").grants[FIND] = "allow"
        self.now = 1_800_000_000.0
        self.telegram = FakeTelegram()

        async def publish(_payload):
            pass
        self.relay = PhoneRelay(self.charter, SimpleNamespace(snapshots={}), False, publish, clock=lambda: self.now,
                                transport=self.telegram)
        self.relay.chat = {"id": 5551, "user": 5551, "name": "Owner", "paired_at": "2026-09-30T10:00:00+00:00"}
        self.presence = self.wired(OwnerPresence(self.charter, self.relay))

    def wired(self, presence):
        self.relay.on_unsent, self.relay.on_sent, self.relay.wanted = presence.unsent, presence.sent, presence.wanted
        return presence

    def find(self, words, card_id):
        return self.presence.find_owner("builder", words, {"kind": "approval", "id": card_id})

    async def test_what_never_went_is_missed_and_what_settled_is_never_sent(self):
        went, settled = self.find("My change for “Lights” waits for you.", "apr_1"), self.find("Another.", "apr_2")
        self.assertEqual((went["status"], went["how"]), ("phoned", "queued"))
        self.presence.approval_changed({"id": "apr_2", "status": "approved"})  # decided in the world meanwhile
        await self.relay.flush()
        texts = [m["text"] for m in self.telegram.sent("sendMessage")]
        self.assertTrue(any("waits for you" in t for t in texts) and not any("Another." in t for t in texts), texts)
        self.assertTrue(went["sent"])
        self.assertEqual((settled["status"], settled["withdrawn_reason"]), ("withdrawn", "decided"))
        back = self.find("Back before it went.", "apr_3")
        self.relay.worlds, self.relay.last_input = 1, self.now  # the owner is back: flush drops the outbox
        await self.relay.flush()
        self.assertEqual(back["status"], "missed")
        # The relay's outbox lives in memory: one queued by an earlier server that never went is missed at start.
        self.relay.worlds = 0
        lost = self.find("Queued as the server stopped.", "apr_4")
        again = self.wired(OwnerPresence(self.charter, self.relay))
        self.assertEqual((again.get(lost["id"])["status"], again.get(went["id"])["status"]), ("missed", "phoned"))
        # Unpairing drops what waits: missed too.
        waiting = again.find_owner("builder", "Waiting when you unpaired.", {"kind": "approval", "id": "apr_5"})
        await self.relay.unpair()
        self.assertEqual(waiting["status"], "missed")


class JobQuestions(Base):
    async def asyncSetUp(self):
        await super().asyncSetUp()
        poll = unittest.mock.patch.object(jobs_module, "POLL", 0.01)
        poll.start()
        self.addCleanup(poll.stop)
        self.told = []

        async def publish(payload):
            self.told.append(payload)
        self.board = Board(self.charter)
        self.agent = Scripted(self.charter, verdict("needs_you", "which lamps", question="All the jetty lamps, or only "
                                                    "the long jetty's?"), verdict("pass", "done", found="Only the long "
                                                    "jetty's lamps are warmer now. The rest are as they were."))
        self.questions = Questions(self.charter, SimpleNamespace(snapshots={}), self.agent, publish)
        self.questions.board = self.board
        self.questions.listeners.append(self.presence.question_changed)
        self.runs = Runs()
        self.jobs = Jobs(self.charter, None, self.agent, publish, fake=True, presence=self.presence,
                         engines={"look": self.runs})
        self.jobs.questions = self.questions
        self.jobs.board, self.board.jobs = self.board, self.jobs
        self.jobs.grader = JobGrader(self.agent)
        Verifier(self.board, self.agent, jobs=self.jobs)
        self.job = self.jobs.of_approval(self.jobs.propose(self.charter.get("genesis"), GOAL)["id"])

    async def until(self, test):
        for _ in range(300):
            if test():
                return
            await asyncio.sleep(0.01)
        self.fail(f"never: job {self.job['state']} ({self.job['line']})")

    async def test_a_jobs_question_is_a_question_answered_on_its_item_and_its_end_replaces_the_ask(self):
        await self.until(lambda: self.job["state"] == "waiting")
        q = self.questions.of_job(self.job["id"])
        self.assertEqual((q["status"], q["text"], q["run_title"]), ("with_you", "All the jetty lamps, or only the "
                                                                     "long jetty's?", "“Warm lamps”"))
        self.assertEqual(self.questions.snapshot()["waiting"], 1)  # the sky's Waiting and Work count it
        asked = self.presence.items[-1]
        self.assertEqual((asked["subject"], asked["class"], asked["status"]), (f"job:{self.job['id']}", "decide",
                                                                              "coming"))
        self.assertIn("asks about “Warm lamps”: All the jetty lamps", asked["message"])
        q["private"] = True
        with self.assertRaises(QuestionError):  # a private lane's question is answered in the world only
            await self.questions.answer(q["id"], "you (phone)", text="only the long jetty")
        q["private"] = False
        await self.questions.answer(q["id"], "you", text="only the long jetty")
        entry = [e for e in self.board.entries(self.job["item_id"]) if e["kind"] == "answer"][-1]
        self.assertEqual((entry["from"], entry["text"]), ("owner", "only the long jetty"))  # Work's own path
        self.assertEqual((asked["status"], asked["withdrawn_reason"]), ("withdrawn", "answered"))
        await self.jobs.loops[self.job["id"]]
        self.assertEqual(self.job["state"], "done")
        came_back = self.presence.items[-1]
        self.assertEqual((came_back["class"], came_back["status"]), ("tell", "coming"))
        self.assertTrue(came_back["message"].startswith("Genesis finished “Warm lamps”: Only the long jetty's lamps "
                                                        "are warmer now… · 2 runs"), came_back["message"])

    async def test_an_answer_genesis_gives_for_you_is_told_to_you(self):
        await self.until(lambda: self.job["state"] == "waiting")
        q = self.questions.of_job(self.job["id"])
        self.board.get(self.job["item_id"])["supervisor"] = "genesis"  # as for another agent's job: Genesis supervises
        self.board.append(self.job["item_id"], "genesis", "steer", "Only the long jetty.")  # for you
        await self.jobs.loops[self.job["id"]]
        self.assertEqual((q["status"], q["answer"]["by"]), ("answered", "genesis"))
        [told] = [r for r in self.presence.items if "for you" in r["message"]]
        self.assertEqual((told["class"], told["agent_id"]), ("tell", "genesis"))
        self.assertIn("question on “Warm lamps” for you: Only the long jetty.", told["message"])

    async def test_stopping_a_waiting_job_withdraws_its_question_and_its_ask(self):
        await self.until(lambda: self.job["state"] == "waiting")
        q = self.questions.of_job(self.job["id"])
        await self.jobs.stop(self.job["id"])
        self.assertEqual((q["status"], q["closed_reason"]), ("withdrawn", "job_ended"))
        self.assertEqual((self.presence.items[-1]["status"], self.presence.items[-1]["withdrawn_reason"]),
                         ("withdrawn", "ended"))
        # At a restart, a job's question waits on only while its job still waits on it.
        other = await self.questions.ask_job({"id": "jb_00000001", "agent_id": "builder", "item_id": ""}, "Which?",
                                             "“X”", "e_1")
        self.questions.keep_jobs({"jb_00000001": "e_2"})
        self.assertEqual(other["status"], "withdrawn")


class AnswerFirst(unittest.TestCase):
    def setUp(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        self.jobs = Jobs(Charter(), None, None, None, fake=True)

    def line(self, state, found="", limit=200, **extra):
        return self.jobs.find_line({"id": "jb_1", "agent_id": "builder", "title": "Darker computer room",
                                    "state": state, "runs": [{}] * extra.pop("runs", 1),
                                    "outcome": {"found": found, "links": [], **extra.pop("outcome", {})}, **extra},
                                   limit)

    def test_the_line_leads_with_what_happened_and_never_cuts_a_fact(self):
        self.assertEqual(self.line("done", "The bookshelf lights now go off with the switch. Ambient is 8%."),
                         "Mason finished “Darker computer room”: The bookshelf lights now go off with the switch…"
                         " · in Work")  # "…": more follows in the outcome
        self.assertEqual(self.line("stuck", line="Stuck", outcome={"next": "It needs to know which lamp you mean."}),
                         "Stuck: Mason on “Darker computer room”: It needs to know which lamp you mean · in Work")
        self.assertTrue(self.line("failed", line="Check failed: the lights stay on").startswith(
            "Didn't finish: Mason on “Darker computer room”: Check failed: the lights stay on"))
        long = self.line("done", "The office " + "is a good deal darker " * 20 + "now.", limit=120, runs=3,
                         outcome={"seen": "couldn't"})
        self.assertLessEqual(len(long), 120)
        self.assertTrue(long.endswith("… · 3 runs · not seen in a picture · in Work"), long)
        rest = []
        crowded = self.jobs.find_line({"id": "jb_1", "agent_id": "builder", "title": "Darker computer room " * 3,
                                       "state": "stuck", "line": "Stuck", "runs": [{}] * 5,
                                       "outcome": {"next": "It can't see the office.", "seen": "couldn't",
                                                   "charts": ["a", "b"], "links": [{"kind": "applied",
                                                                                    "id": "0123456789ab"}]}}, 120, rest)
        self.assertLessEqual(len(crowded), 120)
        for fact in ("5 runs", "2 charts", "not seen in a picture", "applied on its own (commit 01234567), Undo in Work"):
            self.assertTrue(fact in crowded or fact in rest, (fact, crowded, rest))  # whole, in the title or the body
        private = self.jobs.find_line({"id": "jb_2", "agent_id": "lab", "title": "Organization names", "private": True,
                                       "state": "done", "runs": [{}], "outcome": {"found": "Organization X: 4 rows."}})
        self.assertEqual(private, "Analyst finished a job on the data project · in Work")


if __name__ == "__main__":
    unittest.main()
