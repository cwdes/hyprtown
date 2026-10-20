"""Builder's Claude Code engine (claude_code.py), against a stand-in `claude` that replays recorded stream-json.

Never the owner's real CLI: AGORA_CLAUDE points at a script this test writes, which records how it was started (its
arguments and environment) and answers each message it is sent with the next recorded turn."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")

from agora_sidecar import claude_code
from agora_sidecar import reports

claude_code.STOP_GRACE = 0.3  # the stand-in exits at once or is stopped; nothing to wait for
claude_code.CONFINE = False  # the stand-in is a Python script, and bubblewrap binds only the one program (test_sandbox_linux)
from agora_sidecar.agent import run_tool
from agora_sidecar.charter import Charter
from agora_sidecar import sandbox
from agora_sidecar.checks import Checks, FakeChecks
from agora_sidecar.runs import Runs
from agora_sidecar.store import ContractorStore
from agora_sidecar.tasks import TaskRunner
from test_tasks import NORDIC_SCENE, FakeGodot, make_repo

FAKE = '''#!{python}
import json, os, sys, time
args = sys.argv[1:]
with open({record!r}, "a") as f:
    f.write(json.dumps({{"argv": args, "env": dict(os.environ), "cwd": os.getcwd()}}) + "\\n")
if args == ["--version"]:
    print("2.1.289 (Claude Code)")
    sys.exit(0)
if args[:2] == ["auth", "status"]:
    print(json.dumps({auth!r}))
    sys.exit(0)
turns = json.load(open({scenario!r}))
def out(event):
    sys.stdout.write(json.dumps(event) + "\\n")
    sys.stdout.flush()
out({{"type": "system", "subtype": "init", "model": "claude-opus-5-5", "session_id": "s1",
     "tools": ["Task", "Edit", "Glob", "Grep", "Read", "Write"], "mcp_servers": [], "permissionMode": "dontAsk"}})
for number, line in enumerate(sys.stdin):
    for event in turns[min(number, len(turns) - 1)]:
        if "_write" in event:
            path = event["_write"]["path"]
            os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
            with open(path, "w") as f:
                f.write(event["_write"]["text"])
        elif "_sleep" in event:
            time.sleep(event["_sleep"])
        elif "_exit" in event:
            sys.stderr.write(event["_exit"]["stderr"])
            sys.exit(event["_exit"]["code"])
        else:
            out(event)
'''
USAGE = {"input_tokens": 10, "output_tokens": 50, "cache_read_input_tokens": 1000, "cache_creation_input_tokens": 100}
SIGNED_IN = {"loggedIn": True, "authMethod": "claude.ai", "apiProvider": "firstParty", "email": "owner@example.invalid",
             "subscriptionType": "max"}


def assistant(message_id, *blocks, parent=None):
    return {"type": "assistant", "parent_tool_use_id": parent, "session_id": "s1",
            "message": {"id": message_id, "model": "claude-opus-5-5", "role": "assistant", "content": list(blocks),
                        "usage": USAGE}}


def text(words):
    return {"type": "text", "text": words}


def use(use_id, name, **args):
    return {"type": "tool_use", "id": use_id, "name": name, "input": args}


def tool_result(use_id, words, parent=None, error=False):
    return {"type": "user", "parent_tool_use_id": parent, "session_id": "s1",
            "message": {"role": "user", "content": [{"type": "tool_result", "tool_use_id": use_id,
                                                     "content": [{"type": "text", "text": words}], "is_error": error}]}}


def result(words, error=False, subtype="success", status=None):
    return {"type": "result", "subtype": subtype, "is_error": error, "result": words, "num_turns": 3,
            "total_cost_usd": 0.12, "api_error_status": status, "session_id": "s1", "usage": USAGE}


LOG = "Builder log\n\n- recorded by the stand-in\n"
HAPPY = [[
    assistant("m1", text("PLAN:\n1. A scribe writes the log.\n2. Then the summary.")),
    assistant("m2", use("agent1", "Agent", description="Scribe", prompt="Write docs/BUILDER_LOG.md",
                        subagent_type="general-purpose")),
    assistant("s1", use("w1", "Write", file_path="docs/BUILDER_LOG.md", content=LOG), parent="agent1"),
    {"_write": {"path": "docs/BUILDER_LOG.md", "text": LOG}},
    tool_result("w1", "File created", parent="agent1"),
    tool_result("agent1", "Wrote docs/BUILDER_LOG.md with the task."),
    assistant("m3", use("r1", "Read", file_path="docs/BUILDER_LOG.md")),
    tool_result("r1", LOG),
    {"type": "rate_limit_event", "rate_limit_info": {"status": "allowed", "rateLimitType": "five_hour"}},
    result("Recorded the task in docs/BUILDER_LOG.md.\nVIEWS: view:Overview"),
]]


class ClaudeCodeTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        os.environ["AGORA_RUN_SPEED"] = "400"
        os.environ["ANTHROPIC_API_KEY"] = "sk-ant-sentinel-never-passed"
        self.repo = make_repo()  # sets a fresh AGORA_HOME too
        self.folder = Path(tempfile.mkdtemp(prefix="fake-claude-"))
        self.record = self.folder / "calls.jsonl"
        self.published = []

        async def publish(payload):
            self.published.append(json.loads(json.dumps(payload)))

        async def on_approvals():
            pass

        self.charter = Charter()
        support.ask_first(self.charter, "builder", "world.change")  # these tests approve each task themselves
        self.runs = Runs(publish)
        self.runner = TaskRunner(self.runs, self.charter, fake=True, on_approvals=on_approvals,
                                 checks=FakeChecks(), repo=self.repo)
        self.runner.engine.set({"engine": "claude_code"})
        self.builder = self.charter.get("builder")

    async def asyncTearDown(self):
        for name in ("AGORA_RUN_SPEED", "ANTHROPIC_API_KEY", "AGORA_CLAUDE"):
            os.environ.pop(name, None)

    def fake(self, turns, auth=SIGNED_IN):
        scenario = self.folder / "scenario.json"
        scenario.write_text(json.dumps(turns))
        script = self.folder / "claude"
        script.write_text(FAKE.format(python=sys.executable, record=str(self.record), auth=auth,
                                      scenario=str(scenario)))
        script.chmod(0o755)
        os.environ["AGORA_CLAUDE"] = str(script)

    def calls(self):
        return [json.loads(line) for line in self.record.read_text().splitlines()] if self.record.exists() else []

    async def wait_for(self, predicate, timeout=15.0):
        loop = asyncio.get_running_loop()
        deadline = loop.time() + timeout
        while not predicate():
            self.assertLess(loop.time(), deadline, "timed out")
            await asyncio.sleep(0.01)

    def task_run(self):
        return next(r for r in self.runs.snapshots.values() if r.get("source") == "task")

    async def run_task(self):
        tool = run_tool(self.builder, self.charter, ContractorStore("builder"), "propose_task", {
            "title": "Keep a log", "brief": "Record this task in docs/BUILDER_LOG.md.", "budget_usd": 1.0})
        self.assertFalse(tool.is_error, tool.text)
        approval = next(a for a in self.charter.approvals() if a["kind"] == "task.start" and a["status"] == "pending")
        self.assertEqual(self.charter.resolve(approval["id"], "approve")["status"], "approved")
        await self.wait_for(lambda: self.runs.snapshots and self.task_run()["status"] != "running")
        return self.task_run()

    async def test_a_task_runs_through_claude_code_to_review_and_merges_only_on_approval(self):
        self.fake(HAPPY)
        run = await self.run_task()
        self.assertEqual(run["status"], "completed", run.get("detail"))
        self.assertEqual((run["engine"], run["model"]), ("claude_code", "claude-code"))
        # The stream became the run's events: a real subagent span is a helper, its edit its working detail.
        self.assertEqual([(h["label"], h["bench"]) for h in run["helpers"]], [("Scribe", 0)])
        details = [h["detail"] for p in self.published for h in p.get("helpers", []) if h["state"] == "working"]
        self.assertIn("Writing docs/BUILDER_LOG.md", details)
        leads = {p.get("lead_detail") for p in self.published}
        self.assertTrue({"Briefing Scribe", "Reading docs/BUILDER_LOG.md"} <= leads, leads)
        self.assertEqual([a["kind"] for a in run["artifacts"]], ["plan", "report", "diff", "checks"])
        self.assertIn("A scribe writes the log", run["artifacts"][0]["body"])
        self.assertEqual(run["usage"]["engine"], "claude_code")
        self.assertEqual((run["usage"]["spent_usd"], run["usage"]["turns"]), (0.0, 3), "no API credit; three turns")
        self.assertGreater(run["usage"]["estimate_usd"], 0)
        self.assertEqual(run["review"]["summary"], "Recorded the task in docs/BUILDER_LOG.md.")
        self.assertEqual(run["review"]["stat"]["files"], ["docs/BUILDER_LOG.md"])
        # How the CLI was started: restricted, no shell or web, edits only where tasks may write, in the worktree,
        # and with nothing of the server's secrets in its environment.
        [_, _, session] = self.calls()
        argv, env = session["argv"], session["env"]
        for flag in ("-p", "--restricted", "--safe-mode", "--strict-mcp-config", "--no-session-persistence"):
            self.assertIn(flag, argv)
        self.assertEqual(argv[argv.index("--permission-mode") + 1], "dontAsk")
        self.assertEqual(argv[argv.index("--tools") + 1], "Read,Glob,Grep,Edit,Write,Agent")
        self.assertTrue({"Bash", "WebFetch", "WebSearch", "mcp__*"} <= set(argv))
        edits = [a for a in argv if a.startswith("Edit(")]
        self.assertTrue(edits and all(a.startswith(f"Edit(/{session['cwd']}/") for a in edits), edits)
        self.assertNotIn(f"Edit(/{session['cwd']}/data/", " ".join(edits))
        # The world's tests are editable; the tests of enforcement are refused by name (DECISIONS 163).
        self.assertIn(f"Edit(/{session['cwd']}/tests/*.gd)", edits)
        self.assertIn(f"Edit(/{session['cwd']}/tests/permissions_test.gd)", argv[argv.index("--disallowedTools"):])
        # All of the game's code is editable, the player included; the parts that decide permissions are refused by
        # name (DECISIONS 170).
        self.assertIn(f"Edit(/{session['cwd']}/scripts/**/*.gd)", edits)
        for path in ("scripts/ui/pages/approvals.gd", "scripts/sidecar_client.gd", "scripts/updates.gd"):
            self.assertIn(f"Edit(/{session['cwd']}/{path})", argv[argv.index("--disallowedTools"):])
        self.assertEqual(Path(session["cwd"]).name, run["id"], "it runs in the task's private worktree")
        self.assertNotIn("ANTHROPIC_API_KEY", env)
        self.assertFalse([name for name in env if "KEY" in name or "TOKEN" in name], env)
        self.assertNotIn("sk-ant-sentinel", json.dumps(self.calls()))
        # Nothing merges until the owner approves that exact commit.
        self.assertFalse((self.repo / "docs" / "BUILDER_LOG.md").exists())
        [review] = [a for a in self.charter.approvals() if a["kind"] == "task.merge"]
        self.assertEqual((review["status"], review["payload"]["sha"]), ("pending", run["review"]["sha"]))
        self.charter.resolve(review["id"], "approve")
        await self.wait_for(lambda: run.get("merge"))
        self.assertEqual(run["merge"]["status"], "merged")
        self.assertEqual((self.repo / "docs" / "BUILDER_LOG.md").read_text(), LOG)
        self.assertEqual(self.runner.engine.runs_today(), 1)

    async def test_each_run_has_its_own_empty_claude_config_removed_when_it_ends(self):
        """DECISIONS 171: the CLI's CLAUDE_CONFIG_DIR is a folder of the server's, made empty for the run and removed
        after; the sandbox binds only the owner's sign-in into it (test_sandbox_linux)."""
        self.fake(HAPPY)
        seen = []
        real = claude_code.confined

        def spy(command, worktree, env, config):
            seen.append((config, os.listdir(config), config.stat().st_mode & 0o777))
            return real(command, worktree, env, config)

        with mock.patch.object(claude_code, "confined", side_effect=spy):
            run = await self.run_task()
        self.assertEqual(run["status"], "completed", run.get("detail"))
        [(config, listing, mode)] = seen
        self.assertEqual(config, claude_code.agora_home() / "claude-task-home" / run["id"])
        self.assertEqual((listing, mode), ([], 0o700))
        self.assertFalse(config.exists(), "removed when the run ended")

    async def test_failed_checks_and_forbidden_files_go_back_to_claude_code(self):
        self.fake([
            [{"_write": {"path": "data/charter.json", "text": "{\"grants\": \"all\"}\n"}},
             {"_write": {"path": "docs/notes.md", "text": "notes\n"}},
             result("Done.")],
            [result("Done, without the charter.")],
            [{**result("Fixed."),
              "permission_denials": [{"tool_name": "Edit", "tool_input": {"file_path": "data/charter.json"}}]}],
        ])
        failing = FakeChecks()
        verdicts = iter([False, True])
        original = failing.run

        async def run_checks(workspace, out):
            outcome = await original(workspace, out)
            outcome["passed"] = outcome["passed"] and next(verdicts)
            outcome["steps"][0]["passed"] = outcome["passed"]
            return outcome

        failing.run = run_checks
        self.runner.checks = failing
        run = await self.run_task()
        self.assertEqual(run["status"], "completed", run.get("detail"))
        sent = [json.loads(line).get("sent", "") for line in
                (Path(os.environ["AGORA_HOME"]) / "runs" / run["id"] / "claude_code.jsonl").read_text().splitlines()
                if '"sent"' in line]
        self.assertIn("tasks may not change data/charter.json", sent[1])
        self.assertIn("checks failed", sent[2])
        self.assertEqual(run["review"]["stat"]["files"], ["docs/notes.md"], "the charter never reached the review")
        self.assertTrue(run["checks"]["passed"])
        self.assertIn("Claude Code's rules refused 1 step: Editing data/charter.json", run["review"]["summary"])

    async def test_a_nordic_change_is_checked_in_the_nordic_world_and_its_failure_goes_back_to_claude_code(self):
        gulls = "extends RefCounted\n\nconst FLOCK := 12\n"
        self.fake([
            [assistant("m1", text("PLAN:\n1. Gulls over the fjord.")),
             {"_write": {"path": "scripts/nordic/gulls.gd", "text": gulls}},
             result("Added gulls.")],
            [{"_write": {"path": "scripts/nordic/gulls.gd", "text": gulls + "const SUN := 1\n"}},
             result("Fixed the sun.")],
        ])
        godot = FakeGodot({"Nordic smoke test": 1})
        self.runner.checks = Checks()  # the real checks, with Godot stood in for
        with mock.patch.object(sandbox, "available", return_value=True), mock.patch.object(sandbox, "run", godot):
            run = await self.run_task()
        self.assertEqual(run["status"], "completed", run.get("detail"))
        sent = [json.loads(line).get("sent", "") for line in
                (Path(os.environ["AGORA_HOME"]) / "runs" / run["id"] / "claude_code.jsonl").read_text().splitlines()
                if '"sent"' in line]
        # The first check failed in the Nordic world, and Claude Code was told what and where.
        self.assertIn("checks failed", sent[1])
        self.assertIn("- Nordic smoke test: FAILED", sent[1])
        self.assertIn("res://tests/nordic_test.gd:76", sent[1])
        # Twice: the bake and smoke test, then the bake, smoke test and (once it passed) walk. After the first failure
        # the base commit's bake and smoke test ran once, in a copy of their own: they passed there, so the failure was
        # the change's (DECISIONS 217).
        self.assertEqual(godot.steps(), ["Nordic bake", "Nordic smoke test"]
                         + ["Nordic bake", "Nordic smoke test"]
                         + ["Nordic bake", "Nordic smoke test", "Nordic walk probe"])
        self.assertTrue(all("/worktrees/base-" in str(kwargs["cwd"]) for _, kwargs in godot.calls[2:4]))
        # The review card shows the checks; the bake's scene stays out of the change.
        checks = run["review"]["checks"]
        self.assertTrue(checks["passed"])
        self.assertEqual([step["name"] for step in checks["steps"]],
                         ["Nordic bake", "Nordic smoke test", "Nordic walk probe"])
        self.assertIn("scripts/nordic/gulls.gd", run["review"]["stat"]["files"])
        self.assertNotIn(NORDIC_SCENE, run["review"]["stat"]["files"])
        record = next(a for a in run["artifacts"] if a["kind"] == "checks")
        self.assertIn("- Nordic walk probe: passed", record["body"])

    async def test_the_subscription_limit_says_so_and_offers_the_api(self):
        self.fake([[assistant("m1", text("Looking.")),
                    {"type": "rate_limit_event", "rate_limit_info": {"status": "rejected", "resetsAt": 4102444800}},
                    result("Claude AI usage limit reached|4102444800", error=True, subtype="error_during_execution",
                           status=429)]])
        run = await self.run_task()
        self.assertEqual(run["status"], "failed")
        self.assertIn("usage limit was reached", run["detail"])
        self.assertIn("switch the Mason to the API", run["detail"])
        self.assertTrue(self.runner.engine.snapshot()["limit"]["detail"].startswith("Your Claude subscription"))

    async def test_not_signed_in_or_missing_fails_honestly_without_a_session(self):
        self.fake(HAPPY, auth={"loggedIn": False, "authMethod": "none"})
        run = await self.run_task()
        self.assertEqual(run["status"], "failed")
        self.assertIn("not signed in", run["detail"])
        self.assertFalse([c for c in self.calls() if "-p" in c["argv"]], "no session was started")
        self.assertIn("isn't ready", self.runner.engine.snapshot()["note"])
        os.environ["AGORA_CLAUDE"] = str(self.folder / "nowhere")
        self.runs.snapshots.clear()
        run = await self.run_task()
        self.assertIn("isn't installed", run["detail"])

    async def test_without_bubblewrap_it_refuses_rather_than_run_unconfined(self):
        self.fake(HAPPY)
        with mock.patch.object(claude_code, "CONFINE", True), \
                mock.patch.object(claude_code, "confinement_problem", return_value="bubblewrap is not installed"):
            run = await self.run_task()
            self.assertEqual(run["status"], "failed")
            self.assertIn("only inside bubblewrap", run["detail"])
            self.assertIn("Switch the Mason to the API", run["detail"])
            self.assertFalse([c for c in self.calls() if "-p" in c["argv"]], "no session was started")
            self.runner.engine.set({"engine": "auto"})
            self.assertEqual(self.runner.engine.snapshot()["engine"], "api", "Automatic falls back to the API")

    async def test_the_turn_and_time_caps_stop_the_cli(self):
        self.runner.engine.set({"caps": {"max_turns": 5}})
        self.fake([[assistant(f"m{n}", use(f"r{n}", "Read", file_path="docs/NORDIC_LAYOUT.md")) for n in range(9)]
                   + [{"_sleep": 30}, result("never")]])
        run = await self.run_task()
        self.assertEqual(run["status"], "failed")
        self.assertIn("cap of 5 turns", run["detail"])
        self.runs.snapshots.clear()
        self.fake([[assistant("m1", text("Thinking.")), {"_sleep": 30}, result("never")]])
        with mock.patch.object(claude_code, "caps", return_value={"max_turns": 80, "max_minutes": 0.02,
                                                                   "daily_runs": 6}):
            run = await self.run_task()
        # The reason says what it was doing and keeps its last words (the "log cuts off" problem).
        self.assertIn("minute limit while reading the work order before finishing", run["detail"])
        self.assertIn("Its last words: “Thinking.”", run["detail"])

    async def test_a_run_whose_checks_keep_failing_says_which_check_and_why_everywhere(self):
        # As run_ce6021e2 (9 October): the bake passes with a page of notes, the smoke test fails, and Claude Code
        # explains it can't fix it. The reason once sat behind the notes and was cut off; Claude Code's words were lost.
        stuck = "I can't fix it from here: the Controls page is too wide, in code I may not edit."
        self.fake([[{"_write": {"path": "docs/notes.md", "text": "notes\n"}}, assistant("m1", text(stuck)),
                    result(stuck)]])

        class SmokeFails(FakeChecks):
            async def run(self, workspace, out):
                return {"ran": True, "passed": False, "violations": [], "steps": [
                    {"name": "bake", "passed": True, "seconds": 17.0, "summary": "Baked.", "excerpt": "",
                     "notes": ["COAST trees: " + "pine " * 200], "log": str(out / "bake.log")},
                    {"name": "smoke test", "passed": False, "seconds": 4.0, "log": str(out / "smoke.log"),
                     "summary": "Godot reported 1 error, first: SCRIPT ERROR: Assertion failed: controls is wider",
                     "excerpt": "SCRIPT ERROR: Assertion failed: controls is wider (661.0) than (400.0)"}]}

        self.runner.checks = SmokeFails()
        with self.assertLogs("agora", "WARNING") as logged:
            run = await self.run_task()
        self.assertEqual(run["status"], "failed")
        reason = "the final check failed: smoke test said Godot reported 1 error, first: SCRIPT ERROR: Assertion failed"
        self.assertTrue(run["detail"].startswith(f"The checks still failed after 3 attempts: {reason}"), run["detail"])
        self.assertIn(f"/runs/{run['id']}/smoke.log", run["detail"].replace("/checks/", "/"))
        self.assertIn(f"Mason's last words: “{stuck}”", run["detail"])
        self.assertIn("Next step:", run["detail"])
        self.assertIn(reason, "\n".join(logged.output))
        report = reports.recent(1, "builder")[0]
        self.assertEqual(report["approval_id"], run["approval_id"])
        self.assertIn(reason, report["text"])
        self.assertIn("offer the next step", self.runner.recent_work("builder")[-1])

    async def test_checks_that_cant_run_here_end_the_run_at_once(self):
        # 15 October: the checks needed a Godot the server couldn't find; the lead went round three times, saying each
        # time that no edit could make them start. Nothing in a change fixes that: one try, and the reason says so.
        self.fake([[{"_write": {"path": "docs/notes.md", "text": "notes\n"}}, assistant("m1", text("Done.")),
                    result("Done.")]])

        class CantRun(FakeChecks):
            runs = 0

            async def run(self, workspace, out):
                CantRun.runs += 1
                return {"ran": False, "passed": False, "steps": [], "violations": [],
                        "reason": "the checks need Godot at /nowhere/godot"}

        self.runner.checks = CantRun()
        with self.assertLogs("agora", "WARNING"):
            run = await self.run_task()
        self.assertEqual(run["status"], "failed")
        self.assertTrue(run["detail"].startswith("The checks can't run on this computer: the checks need Godot at "
                                                 "/nowhere/godot."), run["detail"])
        self.assertEqual(CantRun.runs, 1)

    async def test_a_question_after_the_summary_is_never_taken_for_the_summary(self):
        # As run_12660940: the summary first, the question about the wading limit last. It was committed as the summary.
        asked = ("I've removed the invisible walls.\n\n**QUESTION:** Should the shores keep their wading limit?\n"
                 "- Keep the limit\n- Remove it everywhere")
        self.assertEqual(claude_code.parse_question(asked),
                         ("Should the shores keep their wading limit?", ["Keep the limit", "Remove it everywhere"]))
        self.assertIsNone(claude_code.parse_question("Done.\n```\nQUESTION: in a code sample\n```"))
        self.fake([[{"_write": {"path": "docs/notes.md", "text": "notes\n"}}, result(asked)],
                   [result("Removed the invisible walls; I kept the wading limit.")]])
        run = await self.run_task()  # this runner can't ask Genesis: the turn goes back to decide
        self.assertEqual(run["status"], "completed", run.get("detail"))
        sent = [json.loads(line).get("sent", "") for line in
                (Path(os.environ["AGORA_HOME"]) / "runs" / run["id"] / "claude_code.jsonl").read_text().splitlines()
                if '"sent"' in line]
        self.assertIn("a turn with a QUESTION: line can't be your summary", sent[1])
        self.assertEqual(run["review"]["summary"], "Removed the invisible walls; I kept the wading limit.")

    async def test_a_cli_that_exits_keeps_the_end_of_its_error_and_its_last_words(self):
        self.fake([[assistant("m1", text("Reading the boardwalk.")),
                    {"_exit": {"code": 3, "stderr": "warming up\n" * 80 + "fatal: the stream broke at line 9\n"}}]])
        run = await self.run_task()
        self.assertEqual(run["status"], "failed")
        self.assertIn("Claude Code exited (exit status 3) before finishing: …", run["detail"])
        self.assertIn("fatal: the stream broke at line 9", run["detail"])
        self.assertIn("Its last words: “Reading the boardwalk.”", run["detail"])

    async def test_the_daily_budget_holds_the_approval(self):
        self.charter.set_permissions([{"contractor_id": "builder", "budget": {"tasks_per_day": 1}}], by="you")
        self.fake(HAPPY)
        await self.run_task()
        tool = run_tool(self.builder, self.charter, ContractorStore("builder"), "propose_task", {
            "title": "Another", "brief": "Record another task in docs/BUILDER_LOG.md.", "budget_usd": 1.0})
        self.assertFalse(tool.is_error, tool.text)
        approval = next(a for a in self.charter.approvals() if a["kind"] == "task.start" and a["status"] == "pending")
        answer = self.charter.resolve(approval["id"], "approve")
        self.assertEqual(answer["status"], "pending")
        self.assertIn("today's 1 Claude Code run", json.dumps(answer))
        self.runner.engine.set({"engine": "api"})
        self.assertEqual(self.runner.engine.snapshot()["engine"], "api")

    def test_the_card_says_plan_and_limits_not_dollars(self):
        snapshot = {"cli": {"state": "ready", "method": "claude.ai", "plan": "max"},
                    "caps": {"max_turns": 80, "max_minutes": 45, "daily_runs": 6}, "runs_today": 1}
        self.assertEqual(claude_code.account_words(snapshot), "your Claude Code subscription (Claude Max)")
        self.assertEqual(claude_code.limits_words(snapshot), "Up to 80 turns · 45 min · task 2 of 6 today")
        self.assertEqual(claude_code.account_words({}), "your Claude Code subscription")
        self.assertIn("API key", claude_code.account_words({"cli": {"method": "api_key"}}))
        self.assertIn("today's 6 tasks are used", claude_code.limits_words({**snapshot, "runs_today": 6}))


if __name__ == "__main__":
    unittest.main()
