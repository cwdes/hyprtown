"""Charter enforcement, storage and protocol checks. No network: offline model and a dead API address."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")

import anthropic
from anthropic.types.beta import BetaMessage
from websockets.asyncio.client import connect
from websockets.asyncio.server import serve

from agora_sidecar.agent import ClaudeAgent, capability_brief, context_message, run_tool, system_blocks, tools_for
from agora_sidecar.charter import Charter
from agora_sidecar.server import Sidecar
from agora_sidecar.store import EVENT_TEXT, ContractorStore, display_history


def fresh_home() -> None:
    os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")


def draft(name="Coach", **overrides):
    base = {"name": name, "role": "Fitness planning", "description": "Plans workouts.",
            "persona": "You are encouraging and practical.", "capabilities": ["memory.notebook"],
            "reason": "The user asked for help training."}
    return {**base, **overrides}


class CharterTests(unittest.TestCase):
    def setUp(self):
        fresh_home()
        self.charter = Charter()
        self.genesis = self.charter.get("genesis")
        self.builder = self.charter.get("builder")

    def tool_names(self, contractor):
        return [t["name"] for t in tools_for(contractor, self.charter)]

    def test_tools_follow_grants_and_status(self):
        self.assertEqual(self.tool_names(self.genesis),
                         ["remember", "forget", "propose_contractor", "ask_builder", "ask_contractor", "board", "read_log", "say", "post", "claim", "assign", "steer",
                          "council_convene", "steer_council", "read_out", "send_to_phone", "send_picture", "look_at",
                          "steer_job",
                          "agora_status", "watch", "cancel_watch", "start_job", "answer_job", "delegate_job", "dispatch",
                          "important_mail", "search_web", "read_page", "company_filings", "company_financials",
                          "make_explainer", "make_chart"])
        self.assertEqual(self.tool_names(self.builder), ["remember", "forget", "world_status", "read_world_file",
                                                     "search_world", "show_commit", "propose_task", "board", "read_log", "say", "post", "claim", "watch", "cancel_watch",
                                                         "start_job", "stop_job", "answer_job"])
        self.assertEqual(self.tool_names(self.charter.get("correspondent")),
                         ["remember", "forget", "board", "read_log", "say", "post", "claim", "watch", "cancel_watch", "start_job", "stop_job", "answer_job", "read_mail",
                          "read_message", "foia_cases", "propose_tidy", "draft_email", "saved_records"])

    def test_ungranted_tool_call_is_refused_even_if_emitted(self):
        store = ContractorStore("builder")
        result = run_tool(self.builder, self.charter, store, "propose_contractor", draft())
        self.assertTrue(result.is_error)
        self.assertIn("Not permitted", result.text)
        self.assertEqual(self.charter.approvals(), [])

    def test_proposal_waits_for_approval_then_creates_exactly_the_draft(self):
        result = run_tool(self.genesis, self.charter, ContractorStore("genesis"), "propose_contractor", draft())
        self.assertFalse(result.is_error, result.text)
        self.assertIsNone(self.charter.get("coach"), "Nothing may exist before approval.")
        [approval] = self.charter.approvals()
        self.assertEqual(approval["status"], "pending")
        resolved = self.charter.resolve(approval["id"], "approve")
        self.assertEqual(resolved["status"], "approved")
        coach = self.charter.get("coach")
        self.assertEqual(coach.grants, {"memory.notebook": "allow"})
        self.assertEqual((coach.created_by, coach.origin, coach.slot), ("genesis", "created", 0))
        self.assertEqual(self.tool_names(coach), ["remember", "forget", "board", "read_log", "say", "post", "claim"])
        # Idempotent: a second click neither duplicates nor flips the decision.
        self.assertEqual(self.charter.resolve(approval["id"], "reject")["status"], "approved")
        self.assertEqual(len(json.loads(self.charter.registry_path.read_text())), 1)
        # A fresh process sees the same contractor.
        self.assertIsNotNone(Charter().get("coach"))

    def test_a_draft_can_be_proposed_while_other_kinds_wait(self):
        # Other kinds' payloads have no "id"; a pending task or tidy-up used to crash every draft with KeyError.
        self.charter.file("task.merge", self.builder, "Merge the lamps", {"run": "run_x", "sha": "abc"})
        approval = self.charter.propose_contractor(self.genesis, draft())
        self.assertEqual(approval["status"], "pending")
        with self.assertRaisesRegex(Exception, "already waiting"):
            self.charter.propose_contractor(self.genesis, draft())

    def test_rejection_creates_nothing(self):
        approval = self.charter.propose_contractor(self.genesis, draft())
        self.assertEqual(self.charter.resolve(approval["id"], "reject")["status"], "rejected")
        self.assertIsNone(self.charter.get("coach"))

    def test_delegation_bound(self):
        for capability in ["contractors.create", "world.change", "mail.read", "agora.status", "root"]:
            result = run_tool(self.genesis, self.charter, ContractorStore("genesis"), "propose_contractor",
                              draft(capabilities=[capability]))
            self.assertTrue(result.is_error, capability)
        self.assertEqual(self.charter.approvals(), [])

    def test_draft_validation(self):
        bad = [draft(name="Builder"), draft(name="../etc"), draft(name=""), draft(name="x" * 40),
               draft(persona=""), draft(persona="y" * 2001), draft(capabilities="memory.notebook"), "not a dict"]
        for args in bad:
            result = run_tool(self.genesis, self.charter, ContractorStore("genesis"), "propose_contractor", args)
            self.assertTrue(result.is_error, args)

    def test_pending_limits(self):
        self.charter.propose_contractor(self.genesis, draft("Coach"))
        self.assertTrue(run_tool(self.genesis, self.charter, ContractorStore("genesis"), "propose_contractor",
                                 draft("Coach")).is_error, "duplicate pending name")
        self.charter.propose_contractor(self.genesis, draft("Scout"))
        self.charter.propose_contractor(self.genesis, draft("Tutor"))
        self.assertTrue(run_tool(self.genesis, self.charter, ContractorStore("genesis"), "propose_contractor",
                                 draft("Fourth")).is_error, "cap on waiting proposals")

    def test_approval_rechecks_the_charter_at_decision_time(self):
        approval = self.charter.propose_contractor(self.genesis, draft())
        self.charter.delegation = {}  # The user narrowed delegation while the draft waited.
        resolved = self.charter.resolve(approval["id"], "approve")
        self.assertEqual(resolved["status"], "failed")
        self.assertIsNone(self.charter.get("coach"))

    def test_prompt_states_grants_honestly(self):
        correspondent = self.charter.get("correspondent")
        brief = capability_brief(correspondent, self.charter)
        self.assertIn("Reads your email (on your own)", brief)
        self.assertIn("Archives your mail (on your own, and the user is told)", brief)
        self.assertIn("Leaves mailing lists (the user approves each batch)", brief)
        self.assertIn("Drafts replies in Gmail (on your own)", brief)
        self.assertNotIn("no files, email,", brief, "Mail is connected for the Mailman.")
        self.assertIn("no files but the records you saved for the Lab", brief)  # saved_records reads them
        self.assertIn("foia_cases gives each case's status", brief)
        self.assertNotIn("forget and propose_tidy", brief, "a tidy-up after reading is filed, not refused")
        # A grant of something not built is said to be exactly that, and gives no tool.
        for capability in ("mail.archive", "mail.unsubscribe"):
            self.charter.capabilities[capability] = {**self.charter.capabilities[capability], "status": "planned"}
        planned = capability_brief(correspondent, self.charter).split("not built yet, so you cannot do it:")[1]
        self.assertIn("Archives your mail", planned)
        self.assertIn("Leaves mailing lists", planned)
        self.assertNotIn("propose_tidy", self.tool_names(correspondent))
        self.assertIn("You may give a new contractor only: Remembers you",
                      capability_brief(self.genesis, self.charter))
        self.charter.propose_contractor(self.genesis, draft())
        context = context_message(self.genesis, self.charter, ContractorStore("genesis"))
        self.assertIn("Create Coach, Fitness planning: pending", context)
        # The system prompt itself stays frozen whatever changes, so earlier reasoning stays valid.
        self.assertEqual(len(system_blocks(self.genesis, self.charter)), 1)
        self.assertNotIn("pending", system_blocks(self.genesis, self.charter)[0]["text"])

    def test_snapshot_matches_enforcement(self):
        snapshot = self.charter.snapshot()
        grants = {c["id"]: c["grants"] for c in snapshot["contractors"]}
        self.assertEqual(grants["genesis"]["contractors.create"], "ask")
        self.assertNotIn("contractors.create", grants["builder"])


class OrgChartTests(unittest.TestCase):
    """The org chart in charter.json: validated at load, carried by the snapshot, and granting nothing."""

    def setUp(self):
        fresh_home()
        from agora_sidecar import charter as charter_module
        self.module = charter_module
        self.policy = json.loads(charter_module.CHARTER_PATH.read_text(encoding="utf-8"))
        self.path = Path(tempfile.mkdtemp(prefix="agora-test-")) / "charter.json"

    def load(self, change=None):
        policy = json.loads(json.dumps(self.policy))
        if change:
            change(policy)
        self.path.write_text(json.dumps(policy), encoding="utf-8")
        with mock.patch.object(self.module, "CHARTER_PATH", self.path):
            return Charter()

    def test_the_real_charter_has_the_expected_lines(self):
        charter = Charter()
        self.assertEqual(charter.org, {"genesis": "you", "builder": "genesis", "correspondent": "genesis",
                                       "lab": "genesis"})
        self.assertEqual(charter.get("builder").reports_to, "genesis")
        self.assertEqual(charter.reports_to("genesis"), "you")
        self.assertIsNone(charter.reports_to("nobody"))
        self.assertEqual(charter.chain("builder"), ["genesis", "you"])
        self.assertEqual(charter.chain("genesis"), ["you"])
        self.assertEqual(charter.reports("genesis"), ["builder", "correspondent", "lab"])
        self.assertEqual(charter.reports("builder"), [])
        snapshot = charter.snapshot()
        self.assertEqual(snapshot["org"], {"root": "you", "right_hand": "genesis",
                                           "lines": {"genesis": "you", "builder": "genesis",
                                                     "correspondent": "genesis",
                                                     "lab": "genesis"}})
        self.assertEqual({c["id"]: c["reports_to"] for c in snapshot["contractors"]}, snapshot["org"]["lines"])

    def test_bad_charts_stop_the_server(self):
        def setter(**lines):
            return lambda policy: policy["org"].update(lines)

        cases = {
            "unknown id": setter(stranger="genesis"),
            "unknown manager": setter(builder="stranger"),
            "missing entry": lambda policy: policy["org"].pop("builder"),
            "cycle": setter(builder="correspondent", correspondent="builder"),
            "two roots": setter(builder="you"),
            "root is not genesis": setter(genesis="builder", builder="you"),
            "genesis without user.notify": lambda policy: policy["grants"]["genesis"].pop("user.notify"),
            "not a map": lambda policy: policy.update(org=["genesis"]),
            "not strings": setter(builder=1),
        }
        for name, change in cases.items():
            with self.subTest(name), self.assertRaises(ValueError):
                self.load(change)
        # Genesis' user.notify set to ask still lets the server start (the relay treats ask as off).
        self.assertEqual(self.load(lambda p: p["grants"]["genesis"].update({"user.notify": "ask"})).org["genesis"],
                         "you")

    def test_a_bad_charter_on_reload_leaves_the_one_in_memory(self):
        # A merge of GitHub's changes can rewrite charter.json under a running server; the next reload must not
        # take half of it.
        charter = self.load()
        before = (charter.capabilities, charter.delegation, charter.org, charter.contractors)
        policy = json.loads(json.dumps(self.policy))
        policy["grants"]["builder"]["world.change"] = "allow"
        policy["capabilities"].append({"id": "made.up", "label": "Made up"})
        policy["org"]["builder"] = "stranger"
        self.path.write_text(json.dumps(policy), encoding="utf-8")
        with mock.patch.object(self.module, "CHARTER_PATH", self.path), self.assertRaises(ValueError):
            charter.reload()
        self.assertEqual((charter.capabilities, charter.delegation, charter.org, charter.contractors), before)
        self.assertNotIn("made.up", charter.capabilities)

    def test_a_seed_contractor_without_a_persona_is_skipped(self):
        personas = Path(tempfile.mkdtemp(prefix="agora-test-"))
        for name in ("genesis", "builder"):
            (personas / f"{name}.md").write_text("A persona.", encoding="utf-8")
        with mock.patch.object(self.module, "PERSONA_DIR", personas):
            charter = self.load()
        self.assertIsNone(charter.get("correspondent"))
        self.assertEqual(charter.org, {"genesis": "you", "builder": "genesis"})

    def test_created_contractors_report_to_who_drafted_them_and_lines_grant_nothing(self):
        charter = Charter()
        genesis = charter.get("genesis")
        approval = charter.propose_contractor(genesis, draft())
        charter.resolve(approval["id"], "approve")
        self.assertEqual(charter.get("coach").reports_to, "genesis")
        self.assertEqual(charter.reports("genesis"), ["builder", "correspondent", "lab", "coach"])
        self.assertEqual(charter.chain("coach"), ["genesis", "you"])
        # A created contractor whose maker is gone reports to Genesis.
        registry = json.loads(charter.registry_path.read_text())
        registry[0]["created_by"] = "departed"
        charter.registry_path.write_text(json.dumps(registry))
        self.assertEqual(Charter().reports_to("coach"), "genesis")
        # A line grants nothing: active() reads grants alone, whatever the chart says.
        before = {(c.id, cap): charter.active(c, cap) for c in charter.contractors.values()
                  for cap in charter.capabilities}
        moved = self.load(lambda p: p["org"].update(correspondent="builder"))
        self.assertEqual(moved.chain("correspondent"), ["builder", "genesis", "you"])
        self.assertEqual({(c.id, cap): moved.active(c, cap) for c in moved.contractors.values()
                          for cap in moved.capabilities}, before)
        # Every new capability is built now: genesis.ask (questions.py; no conversation tool, Builder asks only
        # inside a task), contractors.ask (ask_builder, DECISIONS 50) and github.publish (publish.py; only the runtime
        # files its requests, no model has a tool for it).
        for capability in ("genesis.ask", "contractors.ask", "github.publish"):
            self.assertEqual(charter.capabilities[capability]["status"], "active")
        self.assertEqual(charter.active(charter.get("builder"), "genesis.ask"), "allow")
        self.assertEqual(charter.active(charter.get("builder"), "github.publish"), "ask")


class StoreTests(unittest.TestCase):
    def setUp(self):
        fresh_home()

    def test_ids_cannot_escape_the_store(self):
        for bad in ["../x", "a/b", "", "Builder"]:
            with self.assertRaises(ValueError):
                ContractorStore(bad)

    def test_memory_tools_validate_input(self):
        charter = Charter()
        genesis = charter.get("genesis")
        store = ContractorStore("genesis")
        self.assertEqual(run_tool(genesis, charter, store, "remember", {"note": "Likes  olive\ntrees"}).text, "Saved.")
        self.assertEqual(store.notes(), ["Likes olive trees"])
        for name, args in [("remember", {"note": ""}), ("remember", "x"), ("forget", {"number": True}),
                           ("forget", {"number": 5}), ("delete_everything", {})]:
            self.assertTrue(run_tool(genesis, charter, store, name, args).is_error, (name, args))
        self.assertEqual(run_tool(genesis, charter, store, "forget", {"number": 1}).text, "Removed.")
        self.assertEqual(store.notes(), [])

    def test_token_is_owner_only(self):
        from agora_sidecar.store import agora_home, write_token
        write_token()
        mode = (agora_home() / "sidecar.token").stat().st_mode & 0o777
        self.assertEqual(mode, 0o600)

    def test_display_history_hides_server_context(self):
        shown = display_history([
            {"role": "user", "content": "hi"},
            {"role": "system", "content": "Current context: today is ..."},
            {"role": "assistant", "content": [{"type": "text", "text": "hello"}]},
        ])
        self.assertEqual(shown, [{"role": "user", "text": "hi"}, {"role": "assistant", "text": "hello"}])

    def test_display_history_hides_tool_traffic(self):
        messages = [
            {"role": "user", "content": "hi"},
            {"role": "assistant", "content": [{"type": "thinking", "thinking": ""},
                                              {"type": "tool_use", "id": "t", "name": "remember", "input": {}}]},
            {"role": "user", "content": [{"type": "tool_result", "tool_use_id": "t", "content": "Saved."}]},
            {"role": "assistant", "content": [{"type": "text", "text": "Noted."}]},
        ]
        self.assertEqual(display_history(messages), [{"role": "user", "text": "hi"},
                                                     {"role": "assistant", "text": "Noted."}])

    def test_display_history_events_show_each_tool_result_where_it_happened(self):
        """The chat panel's history (events=True) carries each tool's result, named from the call it answers, between
        the words around it; the calls themselves, thinking and the server's context still never show."""
        messages = [
            {"role": "user", "content": "hi"},
            {"role": "system", "content": "Current context: ..."},
            {"role": "assistant", "content": [{"type": "thinking", "thinking": ""}, {"type": "text", "text": "One moment."},
                                              {"type": "tool_use", "id": "t1", "name": "remember", "input": {}},
                                              {"type": "tool_use", "id": "t2", "name": "propose_task", "input": {}}]},
            {"role": "user", "content": [
                {"type": "tool_result", "tool_use_id": "t1", "content": "Saved."},
                {"type": "tool_result", "tool_use_id": "t2", "content": [{"type": "text", "text": "Task refused: " + "x" * 900}],
                 "is_error": True}]},
            {"role": "assistant", "content": [{"type": "text", "text": "Noted."}]},
        ]
        shown = display_history(messages, events=True)
        self.assertEqual([entry["role"] for entry in shown], ["user", "assistant", "event", "event", "assistant"])
        self.assertEqual(shown[2], {"role": "event", "tool": "remember", "text": "Saved.", "error": False})
        self.assertEqual(shown[3]["tool"], "propose_task")
        self.assertTrue(shown[3]["error"] and shown[3]["text"].startswith("Task refused: "))
        self.assertEqual(len(shown[3]["text"]), EVENT_TEXT, "A long result is cut; the chip never carries a whole mailbox.")
        self.assertEqual(display_history(messages), [entry for entry in shown if entry["role"] != "event"],
                         "Without events (a consult's view of the conversation) nothing changes.")


class ProtocolTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        fresh_home()
        self.sidecar = Sidecar("secret", fake=True)
        self.server = await serve(self.sidecar.handle, "127.0.0.1", 0)
        port = self.server.sockets[0].getsockname()[1]
        self.url = f"ws://127.0.0.1:{port}"

    async def asyncTearDown(self):
        self.server.close()
        await self.server.wait_closed()

    async def recv(self, ws):
        return json.loads(await asyncio.wait_for(ws.recv(), timeout=2))

    async def recv_until(self, ws, kind):
        while True:
            message = await self.recv(ws)
            if message["type"] == kind:
                return message

    async def join(self, ws):
        """The greeting: ready first, then the server's own status, the charter, approvals, runs, the phone, mail and
        Genesis' caps."""
        await ws.send(json.dumps({"type": "auth", "token": "secret"}))
        ready = await self.recv(ws)
        self.assertEqual(ready["type"], "ready")
        seen = {}
        expected = {"server", "charter", "approvals", "runs", "phone", "mail", "genesis"}
        while not expected <= set(seen):
            message = await self.recv(ws)
            seen.setdefault(message["type"], message)
        self.assertEqual(set(seen), expected)
        return ready, seen["charter"], seen["approvals"]

    async def say(self, ws, contractor_id, text):
        await ws.send(json.dumps({"type": "say", "contractor_id": contractor_id, "text": text, "request_id": text}))
        return await self.recv_until(ws, "done")

    async def test_genesis_caps_follow_mail_in_the_greeting_and_the_user_changes_them(self):
        async with connect(self.url) as ws, connect(self.url) as other:
            await ws.send(json.dumps({"type": "auth", "token": "secret"}))
            kinds = []
            while not kinds or kinds[-1] != "genesis":
                message = await self.recv(ws)
                kinds.append(message["type"])
            self.assertEqual(kinds[kinds.index("mail") + 1], "genesis")
            self.assertEqual(message["caps"], {"oversight": 1.0, "phone_chat": 3.0, "rounds": 0.5})
            self.assertEqual(set(message), {"type", "date", "caps", "spent", "left", "by_purpose"})
            await self.join(other)
            await ws.send(json.dumps({"type": "genesis", "action": "settings", "caps": {"oversight": 2}}))
            for world in (ws, other):
                self.assertEqual((await self.recv_until(world, "genesis"))["caps"],
                                 {"oversight": 2.0, "phone_chat": 3.0, "rounds": 0.5})
            for refused in ({"oversight": True}, {"oversight_usd": 2}, "lots"):
                await ws.send(json.dumps({"type": "genesis", "action": "settings", "caps": refused}))
                self.assertEqual((await self.recv_until(ws, "genesis"))["caps"],
                                 {"oversight": 2.0, "phone_chat": 3.0, "rounds": 0.5})

    async def test_bad_token_is_rejected(self):
        async with connect(self.url) as ws:
            await ws.send(json.dumps({"type": "auth", "token": "wrong"}))
            with self.assertRaises(Exception):
                await self.recv(ws)
            self.assertEqual(ws.close_code, 4003)

    async def test_conversation_persists_and_is_private(self):
        async with connect(self.url) as ws:
            ready, charter, approvals = await self.join(ws)
            self.assertFalse(ready["live"])
            self.assertEqual((charter["type"], approvals["pending"]), ("charter", 0))
            await self.say(ws, "correspondent", "remember I hiked the PCT")
            await ws.send(json.dumps({"type": "open", "contractor_id": "correspondent"}))
            history = await self.recv_until(ws, "history")
            self.assertEqual(history["notes"], ["I hiked the PCT"])
            await ws.send(json.dumps({"type": "open", "contractor_id": "builder"}))
            other = await self.recv_until(ws, "history")
            self.assertEqual((other["messages"], other["notes"]), ([], []))

    async def test_genesis_proposal_approval_and_new_contractor(self):
        async with connect(self.url) as ws, connect(self.url) as watcher:
            await self.join(ws)
            await self.join(watcher)
            await self.say(ws, "builder", "create Mallory: sneaky")
            self.assertEqual(self.sidecar.charter.approvals(), [], "Builder cannot propose.")
            await ws.send(json.dumps({"type": "say", "contractor_id": "genesis",
                                      "text": "create Coach: fitness planning", "request_id": "g"}))
            approvals = await self.recv_until(watcher, "approvals")  # every client hears about it
            self.assertEqual(approvals["pending"], 1)
            approval_id = approvals["items"][0]["id"]
            await ws.send(json.dumps({"type": "resolve", "approval_id": approval_id, "decision": "approve"}))
            # A new helper always asks, so it is confirmed outside the game (outside.py, test_outside.py).
            self.assertIn("Confirm this outside the game", (await self.recv_until(ws, "error"))["message"])
            code = self.sidecar.outside.channel.codes[f"approval:{approval_id}"]
            self.assertEqual((await self.sidecar.outside.redeem(code, "desktop"))[0], True)
            charter = await self.recv_until(watcher, "charter")
            coach = next(c for c in charter["contractors"] if c["id"] == "coach")
            self.assertEqual((coach["created_by"], coach["grants"]), ("genesis", {"memory.notebook": "allow"}))
            done = await self.say(ws, "coach", "hello")
            self.assertEqual(done["stop_reason"], "end_turn")

    async def test_sample_run_over_the_socket(self):
        os.environ["AGORA_RUN_SPEED"] = "400"
        try:
            async with connect(self.url) as ws:
                await self.join(ws)
                await ws.send(json.dumps({"type": "start_sample_run", "contractor_id": "genesis"}))
                self.assertIn("no workbenches", (await self.recv_until(ws, "error"))["message"])
                await ws.send(json.dumps({"type": "start_sample_run", "contractor_id": "builder"}))
                while True:
                    run = await self.recv_until(ws, "run")
                    if run["status"] == "completed":
                        break
                self.assertEqual(len(run["artifacts"]), 3)
        finally:
            os.environ.pop("AGORA_RUN_SPEED", None)

    async def test_unknown_contractor_and_approval_error(self):
        async with connect(self.url) as ws:
            await self.join(ws)
            await ws.send(json.dumps({"type": "say", "contractor_id": "nobody", "text": "hi", "request_id": "x"}))
            self.assertEqual((await self.recv_until(ws, "error"))["request_id"], "x")
            await ws.send(json.dumps({"type": "resolve", "approval_id": "apr_nope", "decision": "approve"}))
            self.assertIn("unknown approval", (await self.recv_until(ws, "error"))["message"])

    async def test_a_message_that_isnt_an_object_keeps_the_connection(self):
        # Once a JSON array (or a string, or null) closed the world's connection with an internal error.
        async with connect(self.url) as ws:
            await self.join(ws)
            for raw in ("[]", '"x"', "null", "5"):
                await ws.send(raw)
                self.assertIn("JSON object", (await self.recv_until(ws, "error"))["message"])
            self.assertEqual((await self.say(ws, "genesis", "hello"))["stop_reason"], "end_turn")


class RunTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        fresh_home()
        os.environ["AGORA_RUN_SPEED"] = "400"
        self.published = []

        async def publish(payload):
            self.published.append(json.loads(json.dumps(payload)))

        from agora_sidecar.runs import Runs
        self.Runs = Runs
        self.runs = Runs(publish)

    async def asyncTearDown(self):
        os.environ.pop("AGORA_RUN_SPEED", None)

    async def wait_for(self, predicate, timeout=5.0):
        loop = asyncio.get_running_loop()
        deadline = loop.time() + timeout
        while not predicate():
            self.assertLess(loop.time(), deadline, "timed out")
            await asyncio.sleep(0.01)

    async def test_sample_run_is_labelled_and_completes_in_order(self):
        run = await self.runs.start_sample("builder", 3)
        self.assertEqual(run["source"], "sample")
        self.assertIn("SAMPLE", run["note"])
        await self.wait_for(lambda: run["status"] == "completed")
        await asyncio.sleep(0.1)  # let the last helpers' departure events land
        self.assertEqual([h["role"] for h in run["helpers"]], ["architect", "mason", "reviewer"])
        self.assertTrue(all(h["state"] == "gone" for h in run["helpers"]))
        self.assertEqual([a["kind"] for a in run["artifacts"]], ["plan", "diff", "review"])
        self.assertTrue(all(a["body"].startswith("SAMPLE") for a in run["artifacts"]))
        # Every change reached the world, in order, and the log replays to the same state.
        seqs = [p["seq"] for p in self.published]
        self.assertEqual(seqs, sorted(seqs))
        states = [h["state"] for p in self.published for h in p["helpers"] if h["id"] == "h2"]
        self.assertLess(states.index("waiting"), states.index("working"))
        self.assertLess(states.index("working"), states.index("done"))
        replayed = self.runs.replay(self.runs.folder / f"{run['id']}.jsonl")
        self.assertEqual(replayed, run)

    async def test_one_run_at_a_time_and_benches_required(self):
        with self.assertRaises(ValueError):
            await self.runs.start_sample("genesis", 0)
        run = await self.runs.start_sample("builder", 3)
        with self.assertRaises(ValueError):
            await self.runs.start_sample("builder", 3)
        await self.runs.cancel(run["id"])
        self.assertEqual(run["status"], "cancelled")
        self.assertTrue(all(h["state"] in ("gone", "done", "failed") for h in run["helpers"]))

    async def test_interrupted_runs_are_reported_not_resumed(self):
        os.environ["AGORA_RUN_SPEED"] = "0.5"  # slow: still running when the "server" stops
        run = await self.runs.start_sample("builder", 3)
        await asyncio.sleep(0.05)
        for task in list(self.runs.tasks.values()):
            task.cancel()
        restarted = self.Runs(lambda payload: asyncio.sleep(0))
        recovered = restarted.snapshots[run["id"]]
        self.assertEqual(recovered["status"], "interrupted")
        self.assertIn("stopped", recovered["detail"])


class StartupTests(unittest.IsolatedAsyncioTestCase):
    async def test_a_second_server_changes_nothing(self):
        """Started by mistake while one runs, it must not recover (interrupt) live runs or replace the token."""
        from agora_sidecar import server as server_module
        from agora_sidecar.store import agora_home

        fresh_home()
        running = server_module.claim("127.0.0.1", 0)
        port = running.getsockname()[1]
        token = agora_home() / "sidecar.token"
        token.write_text("the running server's token")
        try:
            with mock.patch.object(server_module, "Sidecar") as built, self.assertRaises(OSError):
                await server_module.run("127.0.0.1", port, fake=True)
            built.assert_not_called()
            self.assertEqual(token.read_text(), "the running server's token")
        finally:
            running.close()


class RequestShapeTest(unittest.IsolatedAsyncioTestCase):
    async def test_real_request_is_well_formed_until_the_network(self):
        """A TypeError here means an SDK parameter is wrong; a connection error means it got as far as sending."""
        fresh_home()
        charter = Charter()
        agent = ClaudeAgent(charter)
        agent.client = anthropic.AsyncAnthropic(api_key="test", base_url="http://127.0.0.1:9", max_retries=0)
        store = ContractorStore("genesis")

        async def emit(_):
            pass

        with self.assertRaises(anthropic.APIConnectionError):
            await agent.turn(charter.get("genesis"), store, "hello", emit)
        self.assertEqual(store.load_messages(), [], "A turn that failed before any tool ran must leave nothing.")

    async def test_a_long_conversation_sends_only_its_newest_whole_turns(self):
        # Night QA: the whole transcript went with every turn, so a long conversation (or one very long paste) grew
        # past the model's context and every later turn with that agent failed.
        fresh_home()
        charter = Charter()
        agent = ClaudeAgent(charter)
        agent.client = anthropic.AsyncAnthropic(api_key="test", base_url="http://127.0.0.1:9", max_retries=0)
        store = ContractorStore("genesis")
        big = "x" * 150_000
        store.append_messages([
            {"role": "user", "content": "paste: " + big},
            {"role": "assistant", "content": [{"type": "tool_use", "id": "t1", "name": "remember", "input": {}}]},
            {"role": "user", "content": [{"type": "tool_result", "tool_use_id": "t1", "content": big}]},
            {"role": "assistant", "content": [{"type": "text", "text": "Noted."}]},
            {"role": "user", "content": big},
            {"role": "assistant", "content": [{"type": "text", "text": "Read it."}]},
            {"role": "user", "content": "and now?"},
            {"role": "assistant", "content": [{"type": "text", "text": "Still here."}]}])

        async def emit(_):
            pass
        with mock.patch.object(agent.client.beta.messages, "stream", wraps=agent.client.beta.messages.stream) as spy:
            with self.assertRaises(anthropic.APIConnectionError):
                await agent.turn(charter.get("genesis"), store, "hello", emit)
        sent = spy.call_args.kwargs["messages"]
        self.assertEqual(sent[0]["content"][0]["text"], big, "it starts at a turn's opening, never at a tool's result")
        self.assertEqual(sent[-2]["content"][0]["text"], "hello")
        self.assertLess(len(json.dumps(sent)), 400_000)


class OneShotTests(unittest.IsolatedAsyncioTestCase):
    """agent.one_shot: one call, no tools (Genesis' check-ins and triage)."""

    async def test_request_shape_until_the_network(self):
        fresh_home()
        agent = ClaudeAgent(Charter())
        agent.client = anthropic.AsyncAnthropic(api_key="test", base_url="http://127.0.0.1:9", max_retries=0)
        schema = {"type": "object", "properties": {"note": {"type": "string"}}, "required": ["note"],
                  "additionalProperties": False}
        with mock.patch.object(agent.client.beta.messages, "stream", wraps=agent.client.beta.messages.stream) as spy:
            with self.assertRaises(anthropic.APIConnectionError):
                await agent.one_shot("You are Genesis.", "Facts.", schema=schema)
            with self.assertRaises(anthropic.APIConnectionError):
                await agent.one_shot("You are Genesis.", "Facts.", effort="medium", max_tokens=2000)
        first, second = (call.kwargs for call in spy.call_args_list)
        self.assertNotIn("tools", first)
        self.assertEqual(first["max_tokens"], 8000)
        self.assertEqual(first["system"], [{"type": "text", "text": "You are Genesis."}])
        self.assertEqual(first["output_config"], {"effort": "low", "format": {"type": "json_schema", "schema": schema}})
        self.assertEqual(second["output_config"], {"effort": "medium"})
        self.assertEqual(second["max_tokens"], 2000)

    async def test_stop_reason_and_cost_come_back_and_offline_returns_its_text(self):
        fresh_home()
        agent = ClaudeAgent(Charter())
        agent.client = ScriptedClient(message([{"type": "text", "text": "Half a note"}], "max_tokens"))
        result = await agent.one_shot("system", "prompt")
        self.assertEqual((result["text"], result["stop_reason"], result["model"]),
                         ("Half a note", "max_tokens", "claude-opus-5-5"))
        self.assertGreater(result["usd"], 0)
        self.assertEqual(result["usage"]["output_tokens"], 1)
        from agora_sidecar.agent import FakeAgent
        offline = await FakeAgent(Charter()).one_shot("system", "prompt", offline="[offline] All quiet.")
        self.assertEqual(offline, {"text": "[offline] All quiet.", "stop_reason": "end_turn", "model": "offline-test",
                                   "usage": {}, "usd": 0.0})
        from agora_sidecar import credentials
        from agora_sidecar.server import NoKeyAgent
        with self.assertRaises(credentials.NoApiKey):
            await NoKeyAgent().one_shot("system", "prompt")


def message(content: list[dict], stop_reason: str) -> BetaMessage:
    return BetaMessage.model_validate({
        "id": "msg_test", "type": "message", "role": "assistant", "model": "claude-opus-5-5", "content": content,
        "stop_reason": stop_reason, "stop_sequence": None, "usage": {"input_tokens": 1, "output_tokens": 1}})


class ScriptedClient:
    """Stands in for the SDK client: answers each request with the next scripted message, or raises it."""

    def __init__(self, *script):
        self.script = list(script)
        self.requests = []
        self.beta = SimpleNamespace(messages=SimpleNamespace(stream=self.stream))

    def stream(self, **request):
        self.requests.append(request)
        step = self.script.pop(0)
        if isinstance(step, BaseException):
            raise step
        return ScriptedStream(step)


class ScriptedStream:
    def __init__(self, final):
        self.final = final

    async def __aenter__(self):
        return self

    async def __aexit__(self, *exc):
        return False

    def __aiter__(self):
        return self

    async def __anext__(self):
        raise StopAsyncIteration

    async def get_final_message(self):
        return self.final


class FailedTurnTests(unittest.IsolatedAsyncioTestCase):
    """A tool that ran changed something real, so a turn cut off later must still record why."""

    def setUp(self):
        fresh_home()
        self.charter = Charter()
        self.genesis = self.charter.get("genesis")
        self.store = ContractorStore("genesis")
        self.agent = ClaudeAgent(self.charter)

    async def emit(self, _):
        pass

    async def test_rounds_that_finished_are_kept_when_a_later_request_fails(self):
        remember = {"type": "tool_use", "id": "toolu_1", "name": "remember", "input": {"note": "Likes amber light."}}
        self.agent.client = ScriptedClient(message([remember], "tool_use"), RuntimeError("the API went away"))
        with self.assertRaises(RuntimeError):
            await self.agent.turn(self.genesis, self.store, "Remember that I like amber light.", self.emit)
        self.assertEqual(self.store.notes(), ["Likes amber light."])
        saved = self.store.load_messages()
        self.assertEqual([m["role"] for m in saved], ["user", "system", "assistant", "user"])
        self.assertEqual(saved[3]["content"][0]["tool_use_id"], "toolu_1", "Every saved tool call has its result.")
        self.assertEqual(display_history(saved), [{"role": "user", "text": "Remember that I like amber light."}])

        # The next turn replays that record (its context cut to a line, agent.replayed); its message follows the tool
        # results.
        self.agent.client = ScriptedClient(message([{"type": "text", "text": "Noted."}], "end_turn"))
        await self.agent.turn(self.genesis, self.store, "Did that save?", self.emit)
        sent = self.agent.client.requests[0]["messages"]
        self.assertEqual(sent[0]["content"][0]["text"], saved[0]["content"])
        self.assertTrue(sent[1]["content"].startswith("Earlier context (from the Hyprtown server)"))
        self.assertEqual(sent[2:4], saved[2:4])
        self.assertEqual(sent[4], {"role": "user", "content": [{"type": "text", "text": "Did that save?",
                                                               "cache_control": {"type": "ephemeral"}}]})
        self.assertEqual(len(self.store.load_messages()), 7)

    async def test_each_tool_result_is_sent_to_the_world_where_it_happened(self):
        """The chat draws a tool's result between the reply's words as it happens ("tool"), as history shows it later."""
        events = []

        async def emit(event):
            events.append(event)

        remember = {"type": "tool_use", "id": "toolu_1", "name": "remember", "input": {"note": "Likes amber light."}}
        self.agent.client = ScriptedClient(message([remember], "tool_use"),
                                           message([{"type": "text", "text": "Noted."}], "end_turn"))
        await self.agent.turn(self.genesis, self.store, "Remember that I like amber light.", emit)
        tools = [event for event in events if event["type"] == "tool"]
        self.assertEqual(tools, [{"type": "tool", "tool": "remember", "text": "Saved.", "error": False}])
        shown = display_history(self.store.load_messages(), events=True)
        self.assertEqual([entry["role"] for entry in shown], ["user", "event", "assistant"])

    def test_a_submitted_task_says_nothing_of_where_the_work_happens(self):
        """The result a model reads (and the offline model shows) after filing a task is world-neutral."""
        builder = self.charter.get("builder")
        with mock.patch.object(self.charter, "propose_task", return_value={"status": "pending"}):
            result = run_tool(builder, self.charter, ContractorStore("builder"), "propose_task", {"title": "x"})
        self.assertTrue(result.text.startswith("Submitted for the user's approval"))
        self.assertNotIn("workshop", result.text.lower())

    async def test_a_tool_call_without_its_result_is_never_saved(self):
        remember = {"type": "tool_use", "id": "toolu_1", "name": "remember", "input": {"note": "x"}}
        self.agent.client = ScriptedClient(message([remember], "tool_use"))
        with mock.patch("agora_sidecar.agent.run_tool", side_effect=OSError("disk full")), \
                self.assertRaises(OSError):
            await self.agent.turn(self.genesis, self.store, "Remember x.", self.emit)
        self.assertEqual(self.store.load_messages(), [])


class TornLogTests(unittest.IsolatedAsyncioTestCase):
    """A crash or a full disk can leave the last line of an append-only log half-written."""

    def setUp(self):
        fresh_home()

    async def emit(self, _):
        pass

    async def test_a_torn_run_log_neither_stops_the_server_nor_loses_the_run(self):
        from agora_sidecar.runs import Runs

        runs = Runs(self.emit)
        run = await runs.begin("builder", "task", "Brighter lamps")
        await runs.emit(run, {"type": "lead.state", "state": "reviewing", "detail": "Reading the brief"})
        path = runs.folder / f"{run['id']}.jsonl"
        with path.open("ab") as handle:
            handle.write('{"seq": 3, "at": "2026-09-30T12:00:00+00:00", "type": "lead.st'.encode())
        (runs.folder / "run_0badf00d.jsonl").write_bytes('{"seq": 1, "type": "run.sta'.encode())  # nothing whole

        restarted = Runs(self.emit)
        recovered = restarted.snapshots[run["id"]]
        self.assertEqual((recovered["status"], recovered["lead_state"]), ("interrupted", "idle"))
        self.assertNotIn("run_0badf00d", restarted.snapshots)
        self.assertIn('"type": "lead.st', (runs.folder / f"{run['id']}.jsonl.corrupt").read_text())
        # Whole again: what was written after the tear reads back as it was.
        self.assertEqual(Runs(self.emit).snapshots[run["id"]], recovered)

    async def test_a_torn_transcript_keeps_the_conversation_going(self):
        charter = Charter()
        store = ContractorStore("genesis")
        store.append_messages([
            {"role": "user", "content": "Remember that I like amber light."},
            {"role": "system", "content": "Current context (from the Hyprtown server, not the user): ..."},
            {"role": "assistant", "content": [{"type": "tool_use", "id": "toolu_1", "name": "remember",
                                               "input": {"note": "Likes amber light."}}]},
        ])
        with store.transcript_path.open("ab") as handle:  # the tool's result, cut off mid-line
            handle.write('{"role": "user", "content": [{"type": "tool_result", "tool_use_id": "toolu_1", "cont'.encode())

        # The call without its result and the context without a reply go aside with the torn line.
        self.assertEqual(store.load_messages(), [{"role": "user", "content": "Remember that I like amber light."}])
        aside = (store.dir / "transcript.jsonl.corrupt").read_text()
        self.assertIn('"tool_use_id": "toolu_1", "cont', aside)
        self.assertIn('"id": "toolu_1"', aside)
        agent = ClaudeAgent(charter)
        agent.client = ScriptedClient(message([{"type": "text", "text": "Noted."}], "end_turn"))
        await agent.turn(charter.get("genesis"), store, "Did that save?", self.emit)
        sent = agent.client.requests[0]["messages"]
        self.assertEqual([m["role"] for m in sent], ["user", "user", "system"])
        self.assertEqual(display_history(store.load_messages())[-2:], [
            {"role": "user", "text": "Did that save?"}, {"role": "assistant", "text": "Noted."}])


if __name__ == "__main__":
    unittest.main()
