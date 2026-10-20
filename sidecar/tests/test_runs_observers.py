"""Run observers (Runs.watch) and the folds the right-hand features add to a run (runs.apply)."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import os
import tempfile
import unittest

os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")

from agora_sidecar.runs import Runs  # noqa: E402


class RunObserverTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        self.order = []

        async def publish(payload):
            self.order.append(("publish", payload["seq"]))

        self.runs = Runs(publish)

    async def test_observers_hear_emitted_events_before_the_world(self):
        heard = []

        def observer(snapshot, event):
            heard.append((snapshot["id"], event["type"], event["seq"], event["at"], snapshot["seq"]))
            self.order.append(("observer", event["seq"]))

        self.runs.watch(observer)
        run = await self.runs.begin("builder", "task", "Fix the gate")
        await self.runs.emit(run, {"type": "lead.state", "state": "working"})
        self.assertEqual([item[1:3] for item in heard], [("run.started", 1), ("lead.state", 2)])
        self.assertTrue(all(item[0] == run["id"] and item[3] and item[2] == item[4] for item in heard))
        self.assertEqual(self.order, [("observer", 1), ("publish", 1), ("observer", 2), ("publish", 2)])
        # A startup record tells no observer.
        self.runs.record(run, {"type": "run.detail", "detail": "kept"})
        self.assertEqual(len(heard), 2)

    async def test_a_raising_observer_stops_nothing(self):
        heard = []

        def broken(snapshot, event):
            raise RuntimeError("boom")

        self.runs.watch(broken)
        self.runs.watch(lambda snapshot, event: heard.append(event["type"]))
        with self.assertLogs("agora", "ERROR"):
            run = await self.runs.begin("builder", "task", "Fix the gate")
        self.assertEqual(heard, ["run.started"])
        self.assertEqual(self.order, [("publish", 1)])
        self.assertEqual(run["status"], "running")

    async def test_checks_checkins_and_questions_fold_even_after_the_run_finished(self):
        run = await self.runs.begin("builder", "task", "Fix the gate", asked_by="genesis")
        self.assertEqual(run["asked_by"], "genesis")
        await self.runs.emit(run, {"type": "run.checks", "checks": {"passed": True, "items": []}})
        await self.runs.emit(run, {"type": "genesis.checkin", "milestone": "checks", "note": "All green.",
                                   "usd": 0.01})
        await self.runs.emit(run, {"type": "question", "question_id": "q1", "status": "open", "text": "Which?",
                                   "options": ["A", "B"]})
        await self.runs.emit(run, {"type": "question", "question_id": "q1", "status": "with_you", "text": "Which?",
                                   "options": ["A", "B"], "decision": "user"})
        await self.runs.emit(run, {"type": "run.finished", "status": "completed"})
        await self.runs.emit(run, {"type": "question", "question_id": "q2", "status": "withdrawn", "text": "Why?",
                                   "closed_reason": "restart"})
        await self.runs.emit(run, {"type": "genesis.checkin", "milestone": "failed", "skipped": "budget"})
        self.assertEqual(run["checks"], {"passed": True, "items": []})
        self.assertEqual([(c["milestone"], c["note"], c["usd"], c["skipped"]) for c in run["checkins"]],
                         [("checks", "All green.", 0.01, ""), ("failed", "", 0.0, "budget")])
        self.assertTrue(all(c["at"] for c in run["checkins"]))
        self.assertEqual([(q["question_id"], q["status"]) for q in run["questions"]],
                         [("q1", "with_you"), ("q2", "withdrawn")])
        self.assertEqual(run["questions"][0]["decision"], "user")
        self.assertIsNone(run["questions"][0]["answer"])
        self.assertEqual(run["questions"][1]["closed_reason"], "restart")
        # The log replays to the same run, and a restart keeps it.
        self.assertEqual(self.runs.replay(self.runs.folder / f"{run['id']}.jsonl"), run)
        self.assertEqual(Runs(self.runs.publish).snapshots[run["id"]], run)


    async def test_the_leads_phase_from_its_steps(self):
        # The world shows the lead's phase (DECISIONS 167): each step the server writes, mapped to one word.
        from agora_sidecar.runs import phase_of
        cases = [("reviewing", "Reading the work order", "read"), ("reviewing", "Reading scripts/x.py", "read"),
                 ("working", "Editing scripts/x.py", "write"),
                 ("working", "Running flag_screens.py on the project's data", "run"),
                 ("reviewing", "Reading what the scripts printed", "run"),
                 ("overseeing", "Running the project's checks", "check"), ("overseeing", "Running the final checks", "check"),
                 ("reviewing", "Reading the check results", "check"), ("reviewing", "Committing the change", "commit"),
                 ("overseeing", "Moving the delivery into the project", "commit"),
                 ("delegating", "Briefing Mason", "delegate"), ("overseeing", "Waiting for helpers", "oversee"),
                 ("needs_you", "Waiting for your answer", "wait")]
        for state, detail, phase in cases:
            self.assertEqual(phase_of(state, detail), phase, detail)
        run = await self.runs.begin("lab", "lab", "Screens")
        await self.runs.emit(run, {"type": "lead.state", "state": "overseeing", "detail": "Running the project's checks"})
        self.assertEqual(run["phase"], "check")
        await self.runs.emit(run, {"type": "run.finished", "status": "failed"})
        self.assertEqual(run["phase"], "failed")
        other = await self.runs.begin("lab", "lab", "Again")
        await self.runs.emit(other, {"type": "run.finished", "status": "cancelled"})
        self.assertEqual(other["phase"], "", "stopped by the owner is neither done nor failed")


if __name__ == "__main__":
    unittest.main()
