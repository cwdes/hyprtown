"""While you were away (away.py): when a world was last here, when the Agora server was off, and the digest a world
gets when it comes back, built from the records alone."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import atexit
import json
import os
import shutil
import tempfile
import unittest
from datetime import datetime, timedelta, timezone

# Never the real home, even while the modules load; removed when the tests are done.
os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
atexit.register(shutil.rmtree, os.environ["AGORA_HOME"], True)

from websockets.asyncio.client import connect
from websockets.asyncio.server import serve

from types import SimpleNamespace

from agora_sidecar.away import (Away, Presence, claude_code_health, digest, iso, job_rows, plan_limit_health)
from agora_sidecar.runs import apply
from agora_sidecar.server import Sidecar
from agora_sidecar.store import agora_home, write_json

T0 = datetime(2026, 9, 1, 18, 0, tzinfo=timezone.utc)


def at(minutes: float) -> datetime:
    return T0 + timedelta(minutes=minutes)


class Clock:
    def __init__(self):
        self.now = T0

    def __call__(self):
        return self.now

    def to(self, minutes: float) -> None:
        self.now = at(minutes)


def fresh_home(test: unittest.TestCase) -> None:
    """A throwaway AGORA_HOME for one test, removed after it."""
    os.environ["AGORA_HOME"] = home = tempfile.mkdtemp(prefix="agora-test-")
    test.addCleanup(shutil.rmtree, home, True)


class PresenceTests(unittest.TestCase):
    def setUp(self):
        fresh_home(self)
        self.clock = Clock()

    def test_a_clean_stop_and_a_short_restart(self):
        server = Presence(self.clock)
        self.assertIsNone(server.start(), "a home that never ran a server has no gap")
        self.assertIsNone(server.arrived(), "nor a world that was here before")
        self.clock.to(30)
        server.stop(world_here=True)  # stopped while a world was connected: the world left then
        self.clock.to(31)
        self.assertIsNone(Presence(self.clock).start(), "a minute's restart is not the server being off")
        restarted = Presence(self.clock)
        self.clock.to(40)
        restarted.stop(world_here=False)
        self.clock.to(180)
        back = Presence(self.clock)
        self.assertEqual(back.start(), {"from": iso(at(40)), "to": iso(at(180)), "kind": "stopped"})
        self.assertEqual(back.arrived(), at(30), "away since the server stopped under the world")

    def test_a_server_that_died_and_one_that_slept(self):
        server = Presence(self.clock)
        server.start()
        server.arrived()
        self.clock.to(1)
        server.beat(world_here=True)
        # No clean stop: the gap starts at the last sign of life, and so does the world's absence.
        self.clock.to(60)
        lost = Presence(self.clock)
        self.assertEqual(lost.start(), {"from": iso(at(1)), "to": iso(at(60)), "kind": "lost"})
        self.assertEqual(lost.arrived(), at(1))
        self.clock.to(61)
        self.assertIsNone(lost.beat(world_here=True), "a heartbeat on time")
        self.clock.to(300)  # the Mac slept: the next heartbeat comes hours late
        self.assertEqual(lost.beat(world_here=True), {"from": iso(at(61)), "to": iso(at(300)), "kind": "paused"})
        self.assertEqual(len(Presence(self.clock).gaps()), 2, "gaps are kept on disk")

    def test_gaps_in_a_window(self):
        presence = Presence(self.clock)
        presence.data["gaps"] = [{"from": iso(at(-60)), "to": iso(at(-10)), "kind": "stopped"},
                                 {"from": iso(at(-5)), "to": iso(at(20)), "kind": "lost"},
                                 {"from": iso(at(30)), "to": iso(at(50)), "kind": "paused"},
                                 {"from": iso(at(200)), "to": iso(at(260)), "kind": "stopped"}]
        self.assertEqual(presence.gaps_between(at(0), at(100)), [
            {"from": iso(at(0)), "to": iso(at(20)), "kind": "lost"},  # starts no earlier than the window
            {"from": iso(at(30)), "to": iso(at(50)), "kind": "paused"}])


class DigestTests(unittest.TestCase):
    def setUp(self):
        fresh_home(self)
        self.folder = agora_home() / "runs"
        self.folder.mkdir(parents=True, exist_ok=True)
        self.runs = [
            # Builder's task: started before the user left, worked, finished and went to review while they were away.
            self.logged("run_task", [
                (-10, {"type": "run.started", "id": "run_task", "contractor_id": "builder", "title": "Warmer lamps",
                       "source": "task"}),
                (-5, {"type": "run.usage", "usage": {"spent_usd": 0.10}}),
                (20, {"type": "run.usage", "usage": {"spent_usd": 0.35}}),
                (25, {"type": "run.review", "review": {"sha": "abc"}}),
                (26, {"type": "run.finished", "status": "completed", "detail": ""})]),
            # Interrupted by a restart while away.
            self.logged("run_cut", [
                (-30, {"type": "run.started", "id": "run_cut", "contractor_id": "builder", "title": "Taller lamps",
                       "source": "task"}),
                (90, {"type": "run.finished", "status": "interrupted",
                      "detail": "The Hyprtown server stopped while this run was in progress."})]),
            # The labelled sample is never news, and a run with nothing in the window says nothing.
            self.logged("run_sample", [
                (-2, {"type": "run.started", "id": "run_sample", "contractor_id": "builder", "title": "Sample: a fountain",
                      "source": "sample"}),
                (10, {"type": "run.finished", "status": "completed", "detail": ""})]),
            self.logged("run_old", [
                (-90, {"type": "run.started", "id": "run_old", "contractor_id": "builder", "title": "Old work",
                       "source": "task"}),
                (-80, {"type": "run.finished", "status": "completed", "detail": ""})]),
        ]
        self.approvals = [
            {"id": "apr_merge", "kind": "task.merge", "requested_by": "builder", "requested_at": iso(at(27)),
             "status": "pending", "summary": "Merge Builder's change: Warmer lamps",
             "payload": {"run_id": "run_task", "title": "Warmer lamps"}},
            {"id": "apr_coach", "kind": "contractor.create", "requested_by": "genesis", "requested_at": iso(at(-20)),
             "status": "approved", "decided_at": iso(at(5)), "decided_by": "charter",
             "summary": "Create Coach, Fitness planning", "payload": {"name": "Coach"}},
            {"id": "apr_waiting", "kind": "task.start", "requested_by": "builder", "requested_at": iso(at(-40)),
             "status": "pending", "summary": "Start work: Older idea", "payload": {"title": "Older idea"}},
            {"id": "apr_done", "kind": "task.start", "requested_by": "builder", "requested_at": iso(at(-50)),
             "status": "rejected", "decided_at": iso(at(-45)), "decided_by": "you", "summary": "Start work: Nope",
             "payload": {"title": "Nope"}},
        ]
        chat = agora_home() / "contractors" / "genesis"
        chat.mkdir(parents=True)
        (chat / "usage.jsonl").write_text("".join(json.dumps(line) + "\n" for line in [
            {"at": iso(at(-30)), "cost_usd": 1.0}, {"at": iso(at(15)), "cost_usd": 0.05}, "not a turn"]))

    def logged(self, run_id: str, timed: list) -> dict:
        """A run's log, written with its events' times, and the snapshot it replays to."""
        snapshot: dict = {}
        with (self.folder / f"{run_id}.jsonl").open("w") as handle:
            for seq, (minutes, event) in enumerate(timed, 1):
                event = {"seq": seq, "at": iso(at(minutes)), **event}
                handle.write(json.dumps(event) + "\n")
                apply(snapshot, event)
        return snapshot

    def digest(self, since, until, gaps=()):
        return digest(since, until, self.runs, self.folder, self.approvals, list(gaps))

    def test_what_happened_in_the_window_with_ids(self):
        gap = {"from": iso(at(60)), "to": iso(at(90)), "kind": "stopped"}
        news = self.digest(at(0), at(120), [gap])
        self.assertEqual((news["type"], news["since"], news["until"]), ("since", iso(at(0)), iso(at(120))))
        # Chronological, each with the id of its record.
        self.assertEqual([(item["kind"], item["id"]) for item in news["items"]], [
            ("approval", "apr_coach"), ("run", "run_task"), ("approval", "apr_merge"), ("run", "run_cut")])
        task, merge, cut = news["items"][1], news["items"][2], news["items"][3]
        self.assertEqual({key: task[key] for key in ("contractor_id", "title", "status", "started", "ended", "review",
                                                     "merge", "spent_usd", "at")},
                         {"contractor_id": "builder", "title": "Warmer lamps", "status": "completed", "started": False,
                          "ended": "completed", "review": True, "merge": "", "spent_usd": 0.25, "at": iso(at(26))})
        self.assertEqual((merge["what"], merge["status"], merge["arrived"], merge["decided"], merge["run_id"]),
                         ("task.merge", "pending", True, False, "run_task"))
        coach = news["items"][0]
        self.assertEqual((coach["arrived"], coach["decided"], coach["decided_by"], coach["title"], coach["at"]),
                         (False, True, "charter", "Coach", iso(at(5))))
        self.assertEqual((cut["ended"], cut["detail"]), ("interrupted",
                                                         "The Hyprtown server stopped while this run was in progress."))
        self.assertEqual(news["waiting"], 2, "every approval waiting now, the old one too")
        self.assertEqual(news["spend"], {"usd": 0.3, "tasks_usd": 0.25, "chat_usd": 0.05, "chat_turns": 1,
                                         "genesis_usd": 0.0})
        self.assertEqual(news["gaps"], [gap])

    def test_questions_brought_to_you(self):
        def asked(qid, status, decision, reached, answer=None):
            return {"id": qid, "asker": "builder", "run_id": "run_task", "run_title": "Warmer lamps",
                    "text": f"Question {qid}?", "options": ["Yes", "No"], "status": status, "asked_at": iso(at(reached - 1)),
                    "triage": {"decision": decision, "note": "", "at": iso(at(reached))} if decision else None,
                    "answer": answer, "closed_reason": ""}
        questions = [
            asked("q_waiting", "with_you", "to_user", 30),                         # reached you while away, still waits
            asked("q_phone", "answered", "to_user", -20,                           # reached you before; answered by phone
                  {"text": "Yes", "option": 0, "by": "you (phone)", "at": iso(at(45))}),
            asked("q_expired", "expired", "to_user", 50),                          # reached you, nobody answered in time
            asked("q_genesis", "answered", "answer", 35,                           # Genesis settled it: not news here
                  {"text": "Blue", "option": None, "by": "genesis", "at": iso(at(35))}),
            asked("q_before", "answered", "to_user", -30,                          # all before the window
                  {"text": "No", "option": 1, "by": "you", "at": iso(at(-25))}),
            asked("q_open", "with_genesis", None, 40),                             # still with Genesis: not yours yet
        ]
        news = digest(at(0), at(120), self.runs, self.folder, self.approvals, [], questions)
        found = {item["id"]: item for item in news["items"] if item["kind"] == "question"}
        self.assertEqual(sorted(found), ["q_expired", "q_phone", "q_waiting"])
        waiting = found["q_waiting"]
        self.assertEqual({key: waiting[key] for key in ("asker", "title", "run_id", "status", "arrived", "answered", "at")},
                         {"asker": "builder", "title": "Question q_waiting?", "run_id": "run_task", "status": "with_you",
                          "arrived": True, "answered": False, "at": iso(at(30))})
        self.assertEqual((found["q_phone"]["arrived"], found["q_phone"]["answered"], found["q_phone"]["answered_by"],
                          found["q_phone"]["at"]), (False, True, "you (phone)", iso(at(45))))
        self.assertEqual((found["q_expired"]["status"], found["q_expired"]["at"]), ("expired", iso(at(50))),
                         "expired is said by its status; its time is when it reached you, the only one recorded")
        self.assertEqual(news["questions_waiting"], 1)
        # In time order with the rest; a world with no questions file gets none and a count of 0.
        order = [item["at"] for item in news["items"]]
        self.assertEqual(order, sorted(order))
        self.assertEqual(self.digest(at(0), at(120))["questions_waiting"], 0)

    def test_the_window_bounds(self):
        # The second a world left it saw; up to `until` is in.
        news = self.digest(at(26), at(27))
        self.assertEqual([item["id"] for item in news["items"]], ["apr_merge"])
        self.assertIsNone(self.digest(at(200), at(300)), "nothing happened: no digest at all")
        self.assertIsNone(self.digest(None, at(300)), "a world never here before gets none")
        self.assertIsNotNone(self.digest(at(200), at(300), [{"from": iso(at(210)), "to": iso(at(250)), "kind": "lost"}]),
                             "the server being off is news by itself")


def job(job_id, title, minutes, state="done", agent="builder", found="", **more):
    """A job record as jobs.json keeps it, filed `minutes` after T0 and ended five minutes later."""
    record = {"id": job_id, "agent_id": agent, "title": title, "state": state, "created_at": iso(at(minutes)),
              "finished_at": iso(at(minutes + 5)) if state not in ("running", "paused", "proposed") else "",
              "line": "Done and checked" if state == "done" else "Stuck", "engine": "task",
              "outcome": {"found": found, "did": "", "counts": []},
              "runs": [{"n": 1, "ref": f"run_{job_id}", "status": "completed" if state == "done" else "failed",
                        "started_at": iso(at(minutes)), "finished_at": iso(at(minutes + 5)), "reason": ""}]}
    record.update(more)
    return record


class ComingBackTests(unittest.TestCase):
    """Coming back (DECISIONS 258): one row per request, answer first, attempts folded, health first."""

    def setUp(self):
        fresh_home(self)

    def test_one_row_per_request_answer_first_attempts_folded(self):
        jobs = [
            job("jb_1", "Make the office darker", 10, "stuck"),
            job("jb_2", "Make the office darker (retry)", 30, found="The office is dark now. Blinds are down."),
            job("jb_3", "Count the county's rows", 40, agent="lab", private=True,
                found="Names that never leave the Lab.", outcome={"found": "Names.", "counts": [{"n": 12, "what": "rows"}]}),
            job("jb_4", "Make the office darker", -3000, found="Long ago."),  # outside the window and the 48 h fold
            job("jb_5", "A bench by the window", -200),  # nothing in the window
        ]
        rows, owner = job_rows(jobs, at(0), at(120))
        self.assertEqual([(row["id"], row["tries"]) for row in rows], [("jb_3", 1), ("jb_2", 2)], "newest change first")
        darker, private = rows[1], rows[0]
        self.assertEqual(darker["answer"], "The office is dark now.", "its first sentence of what it found")
        self.assertEqual((darker["status"]["state"], darker["attempts"]), ("done", ["jb_1"]))
        self.assertEqual(private["answer"], "12 rows", "a private lane: counts only")
        self.assertEqual(owner["run_jb_1"], "jb_2", "an earlier attempt's records belong to the row")
        stuck = job_rows([job("jb_6", "Fix the lamps", 10, "stuck", runs=[{"n": 1, "ref": "run_x", "status": "failed",
                                                                            "reason": "The checks failed. Twice."}])],
                         at(0), at(120))[0][0]
        self.assertEqual((stuck["answer"], stuck["status"]["state"]), ("The checks failed.", "failed"))
        across = job("jb_8", "Count and map the rows", 10, agent="genesis", found="Words from a private step.",
                     steps=[{"n": 1, "agent": "lab", "private": True}, {"n": 2, "agent": "builder", "private": False}],
                     outcome={"found": "Words from a private step.", "counts": [{"n": 1234567, "what": "rows"}]})
        rows, owner = job_rows([across, job("jb_9", "Something else", 20)], at(0), at(120), listed=1)
        row = rows[1]  # the older of the two; only the newer is listed
        self.assertEqual((row["answer"], row["private"], row["steps"]), ("1,234,567 rows", True, ["lab"]),
                         "a job across agents with a private step: counts only, in plain numbers")
        self.assertNotIn("run_jb_8", owner, "only the listed rows' records are folded away")

    def test_a_live_reask_and_small_words_never_fold(self):
        warmer = job("jb_w", "Make the dock lights warmer", 10, found="They are warmer now.")
        brighter = job("jb_b", "Make the dock lights brighter", 30, "running", line="Run 1: working")
        bench = [job("jb_c", "Add a bench to the cliff house", 40), job("jb_l", "Add a bench to the library", 50)]
        rows, owner = job_rows([warmer, brighter] + bench, at(0), at(120))
        found = {row["id"]: row for row in rows}
        self.assertEqual(sorted(found), ["jb_b", "jb_c", "jb_l", "jb_w"], "a job still going is its own row")
        self.assertEqual((found["jb_w"]["answer"], found["jb_w"]["ended"], found["jb_w"]["tries"]),
                         ("They are warmer now.", True, 1), "the done one keeps its answer")
        self.assertEqual((owner["run_jb_w"], owner["run_jb_b"]), ("jb_w", "jb_b"))

    def test_the_digest_groups_by_job_and_says_health_first(self):
        folder = agora_home() / "runs"
        folder.mkdir(parents=True, exist_ok=True)
        jobs = [job("jb_2", "Make the office darker", 30, found="Dark now.")]
        approvals = [{"id": "apr_q", "kind": "repo.publish", "requested_by": "builder", "requested_at": iso(at(50)),
                      "status": "pending", "summary": "Publish main", "payload": {}}]
        others = [{"kind": "find", "id": "fnd_1", "contractor_id": "builder", "title": "Done", "status": "missed",
                   "card": {"kind": "job", "id": "jb_2"}, "at": iso(at(36))},
                  {"kind": "find", "id": "fnd_2", "contractor_id": "builder", "title": "Settled elsewhere",
                   "status": "withdrawn", "subject": "card:apr_x", "at": iso(at(37))}]
        gap = {"from": iso(at(60)), "to": iso(at(90)), "kind": "stopped"}
        news = digest(at(0), at(120), [], folder, approvals, [gap], others=others, jobs=jobs,
                      health=[{"kind": "phone", "now": True}], reason="idle")
        self.assertEqual(news["reason"], "idle")
        self.assertEqual([(entry["kind"], entry["fresh"]) for entry in news["health"]],
                         [("server_off", True), ("phone", False)],
                         "the gaps, then the rest; one that only still holds isn't news back at an open world")
        self.assertEqual([row["id"] for row in news["jobs"]], ["jb_2"])
        found = {item["id"]: item for item in news["items"]}
        self.assertEqual(found["fnd_1"]["job_id"], "jb_2", "its notice folds into the job's row")
        self.assertNotIn("fnd_2", found, "a withdrawn notice is no news")
        self.assertEqual(news["needs"], 1, "a card that came while away still waits")

    def test_claude_code_and_the_plan_limit(self):
        runs = [{"id": "run_a", "source": "lab", "status": "failed", "started_at": iso(at(9)), "finished_at": iso(at(10)),
                 "detail": "Claude Code isn't signed in (or its sign-in expired). Sign in with `claude auth login`."},
                {"id": "run_b", "source": "lab", "status": "failed", "started_at": iso(at(19)), "finished_at": iso(at(20)),
                 "detail": "Claude Code isn't signed in (or its sign-in expired)."},
                {"id": "run_c", "source": "task", "status": "completed", "started_at": iso(at(45)),
                 "finished_at": iso(at(50))}]
        said = claude_code_health(runs, [], at(0), at(120), {"state": "ready"})
        self.assertEqual((said["from"], said["to"], said["back"], said["now"], said["count"]),
                         (iso(at(10)), iso(at(20)), iso(at(45)), False, 2),
                         "the runs that ended on it, first to last, and when one next got through")
        still = claude_code_health(runs[:2], [], at(0), at(120), {"state": "signed_out"})
        self.assertTrue(still["now"] and still["clears"].startswith("Sign in again"))
        failed_later = runs[:2] + [{"id": "run_d", "source": "task", "status": "failed", "started_at": iso(at(45)),
                                    "finished_at": iso(at(46)), "detail": "The checks failed."}]
        self.assertTrue(claude_code_health(failed_later, [], at(0), at(120), {"state": "error"})["now"],
                        "a later run that failed otherwise didn't get through")
        silent = [{"id": "run_e", "source": "lab", "status": "failed", "finished_at": iso(at(10)),
                   "detail": "Claude Code didn't answer (TimeoutExpired). Or switch the Mason to the API."}]
        self.assertEqual(claude_code_health(silent, [], at(0), at(120), {"state": "error"})["count"], 1)
        self.assertIsNone(claude_code_health([], [job("jb_1", "Done", 10)], at(0), at(120), {"state": "signed_out"}),
                          "the check alone is news only while a job waits to run on it")
        paused = job("jb_7", "Analyse", 5, "running", runs=[
            {"n": 1, "ref": "run_p", "status": "failed", "verdict": "paused", "counted": False,
             "started_at": iso(at(5)), "finished_at": iso(at(15))},
            {"n": 2, "ref": "run_q", "status": "completed", "started_at": iso(at(70)), "finished_at": iso(at(80))}])
        limit = plan_limit_health([], [paused], at(0), at(120))
        self.assertEqual((limit["from"], limit["to"], limit["now"], limit["count"]), (iso(at(15)), iso(at(70)), False, 1))
        stopped = job("jb_s", "Analyse", 5, "stopped", runs=[
            {"n": 1, "ref": "run_s", "status": "failed", "verdict": "paused", "counted": False,
             "started_at": iso(at(5)), "finished_at": iso(at(15))}])
        stopped["finished_at"] = iso(at(40))
        ended = plan_limit_health([], [stopped], at(0), at(120))
        self.assertEqual((ended["to"], ended["now"]), (iso(at(40)), False), "it ended with the job, not \"now\"")

    def test_coming_back_after_the_computer_slept(self):
        """Waking, the heartbeat that records the night may come after the owner touches the world: back() beats first."""
        clock = Clock()
        runs = SimpleNamespace(snapshots={}, folder=agora_home() / "runs")
        away = Away(runs, SimpleNamespace(approvals=lambda: []), clock)
        clock.to(600)  # asleep from minute 0 (the last beat) to minute 600
        news = away.back(at(-5).timestamp())
        self.assertIsNotNone(news)
        self.assertEqual([(entry["kind"], entry["from"], entry["to"]) for entry in news["health"]],
                         [("paused", iso(at(0)), iso(at(600)))])
        self.assertIsNone(away.back(at(590).timestamp()), "told once")


class ServerTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        fresh_home(self)
        now = datetime.now(timezone.utc).replace(microsecond=0)
        self.left = now - timedelta(hours=3)
        # A world left three hours ago and the server stopped an hour later; since then a review arrived.
        write_json(agora_home() / "presence.json", {
            "server": {"started_at": iso(self.left - timedelta(hours=1)), "beat_at": iso(self.left + timedelta(hours=1)),
                       "stopped_at": iso(self.left + timedelta(hours=1))},
            "world": {"here": False, "seen_at": iso(self.left)}})
        write_json(agora_home() / "approvals.json", [
            {"id": "apr_review", "kind": "task.merge", "requested_by": "builder",
             "requested_at": iso(self.left + timedelta(minutes=30)), "status": "pending",
             "summary": "Merge Builder's change: Warmer lamps", "payload": {"run_id": "run_x", "title": "Warmer lamps"}}])
        self.sidecar = Sidecar("secret", fake=True)
        self.server = await serve(self.sidecar.handle, "127.0.0.1", 0)
        self.url = f"ws://127.0.0.1:{self.server.sockets[0].getsockname()[1]}"

    async def asyncTearDown(self):
        self.server.close()
        await self.server.wait_closed()

    async def greeting(self, ws) -> list[dict]:
        """Everything the server says on connecting, until it goes quiet."""
        await ws.send(json.dumps({"type": "auth", "token": "secret"}))
        messages = []
        while True:
            try:
                messages.append(json.loads(await asyncio.wait_for(ws.recv(), timeout=0.5)))
            except asyncio.TimeoutError:
                return messages

    async def test_a_world_coming_back_hears_what_happened_once(self):
        async with connect(self.url) as ws:
            messages = await self.greeting(ws)
            self.assertEqual([message["type"] for message in messages][:6],
                             ["ready", "server", "charter", "approvals", "runs", "since"])
            news = messages[5]
            self.assertEqual(news["since"], iso(self.left))
            self.assertEqual([(item["kind"], item["id"]) for item in news["items"]], [("approval", "apr_review")])
            self.assertEqual(news["waiting"], 1)
            [gap] = news["gaps"]
            self.assertEqual((gap["from"], gap["kind"]), (iso(self.left + timedelta(hours=1)), "stopped"))
            # A second world joining one that is here was not away.
            async with connect(self.url) as other:
                self.assertNotIn("since", [message["type"] for message in await self.greeting(other)])
        await asyncio.sleep(0.2)
        world = json.loads((agora_home() / "presence.json").read_text())["world"]
        self.assertFalse(world["here"], "the last world leaving is recorded")
        async with connect(self.url) as ws:
            self.assertNotIn("since", [message["type"] for message in await self.greeting(ws)],
                             "nothing new since it left a moment ago")

    async def test_coming_back_to_an_open_world(self):
        async def away_and_back(idle: float) -> None:
            await ws.send(json.dumps({"type": "presence", "idle_seconds": idle}))
            await asyncio.sleep(0.1)
            self.assertTrue(self.sidecar.relay.away(), "away, as relay.py reads it")
            await ws.send(json.dumps({"type": "presence", "idle_seconds": 0}))

        def card(card_id: str, at_time: datetime) -> dict:
            return {"id": card_id, "kind": "task.start", "requested_by": "builder", "requested_at": iso(at_time),
                    "status": "pending", "summary": f"Start work: {card_id}", "payload": {"title": card_id}}

        approvals = json.loads((agora_home() / "approvals.json").read_text())
        async with connect(self.url) as ws:
            await self.greeting(ws)  # the world came back from a closed game: told once, as above
            # Away 20 minutes in the open world, and a card came meanwhile: back, it hears that card.
            now = datetime.now(timezone.utc).replace(microsecond=0)
            approvals.append(card("apr_fresh", now - timedelta(minutes=5)))
            write_json(agora_home() / "approvals.json", approvals)
            await away_and_back(1200)
            news = await self.next_of(ws, "since")
            self.assertEqual(news["reason"], "idle")
            self.assertIn(("approval", "apr_fresh"), [(item["kind"], item["id"]) for item in news["items"]])
            self.assertEqual(news["needs"], 1)
            # A card comes; away 5 minutes (relay.py set to 2): shorter than MIN_AWAY, so not yet told.
            await ws.send(json.dumps({"type": "phone", "action": "settings", "away_after_minutes": 2}))
            await asyncio.sleep(1.1)
            approvals.append(card("apr_later", datetime.now(timezone.utc)))
            write_json(agora_home() / "approvals.json", approvals)
            await asyncio.sleep(1.1)
            await away_and_back(300)
            with self.assertRaises(asyncio.TimeoutError):
                await self.next_of(ws, "since")
            # Away long enough: told that card, and only it (the first was told already).
            await away_and_back(1200)
            news = await self.next_of(ws, "since")
            self.assertEqual([item["id"] for item in news["items"] if item["kind"] == "approval"], ["apr_later"])
            # Away again with nothing new: nothing.
            await away_and_back(1200)
            with self.assertRaises(asyncio.TimeoutError):
                await self.next_of(ws, "since")

    async def next_of(self, ws, kind: str) -> dict:
        """The next message of this kind (other broadcasts pass); TimeoutError when none comes."""
        while True:
            message = json.loads(await asyncio.wait_for(ws.recv(), timeout=0.5))
            if message.get("type") == kind:
                return message
