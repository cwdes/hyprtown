"""Trust levels (charter v2, DECISIONS 140): the level table, always_ask, the v1 migration, suggestions and reports, the
daily budgets, and that only the owner, through the world, changes levels and budgets.

No network: the offline agent and a throwaway AGORA_HOME per test."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path
from unittest import mock

os.environ.setdefault("AGORA_HOME", tempfile.gettempdir())  # replaced per test, before anything reads it

from websockets.asyncio.client import connect
from websockets.asyncio.server import serve

from agora_sidecar import agent, budgets, charter as charter_module, consult, mail, reports, tasks
from agora_sidecar.away import digest
from agora_sidecar.charter import (LEVELS, RISKS, Charter, NotTheOwner, RetryLater, migrate_v1,
                                   resolve_level)
from agora_sidecar.server import Sidecar

FIXTURES = Path(__file__).parent / "fixtures"
TASK = {"title": "Warmer lamps", "brief": "Make the hall's lamps a warmer white; check the hall still bakes.",
        "budget_usd": 1.0}


def cap(risk, always=None):
    return {"id": "x", "risk": risk, "always_ask": risk in ("outward", "money", "destructive") if always is None
            else always, "status": "active"}


class LevelTableTests(unittest.TestCase):
    def table(self, level, risk, always=None):
        decision = resolve_level(level, cap(risk, always))
        return decision.outcome + ("+report" if decision.report else "")

    def test_every_level_against_every_risk(self):
        expected = {
            #         watch      suggest     ask    tell
            "read": ("act", "act", "ask", "act"),
            "draft": ("refuse", "act", "ask", "act"),
            "change": ("refuse", "suggest", "ask", "act+report"),
            "outward": ("refuse", "suggest", "ask", "ask"),
            "money": ("refuse", "suggest", "ask", "ask"),
            "destructive": ("refuse", "suggest", "ask", "ask"),
        }
        self.assertEqual(set(expected), set(RISKS))
        for risk, outcomes in expected.items():
            self.assertEqual(tuple(self.table(level, risk) for level in LEVELS), outcomes, risk)
            for nothing in ("deny", None, "allow", "root"):
                self.assertEqual(self.table(nothing, risk), "refuse", f"{nothing!r} gives nothing ({risk})")

    def test_always_ask_holds_whatever_the_risk_says(self):
        """A capability the charter marks always_ask never acts on its own, even a read or a draft."""
        for risk in ("read", "draft", "change"):
            self.assertEqual([self.table(level, risk, always=True) for level in LEVELS],
                             ["refuse", "suggest", "ask", "ask"], risk)

    def test_modes_are_what_every_call_site_reads(self):
        self.assertEqual(resolve_level("tell", cap("change")).mode, "allow")
        self.assertEqual(resolve_level("ask", cap("change")).mode, "ask")
        self.assertEqual(resolve_level("suggest", cap("change")).mode, "suggest")
        self.assertIsNone(resolve_level("watch", cap("change")).mode)


class CharterTests(unittest.TestCase):
    def setUp(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        self.home = Path(home.name)
        self.charter = Charter()

    def level(self, contractor_id, capability, level):
        return self.charter.set_permissions([{"contractor_id": contractor_id, "capability": capability,
                                              "level": level}], by="you")

    def write_charter(self, policy) -> Path:
        path = self.home / "charter.json"
        path.write_text(json.dumps(policy), encoding="utf-8")
        return path

    # ---- the migration ----

    def test_a_v1_charter_loads_with_exactly_the_same_grants(self):
        v1 = json.loads((FIXTURES / "charter_v1.json").read_text(encoding="utf-8"))
        with mock.patch.object(charter_module, "CHARTER_PATH", FIXTURES / "charter_v1.json"):
            old = Charter()
        self.assertEqual(old.source_version, 1)
        for contractor_id, grants in v1["grants"].items():
            self.assertEqual(old.get(contractor_id).grants, grants, contractor_id)
        self.assertEqual(old.get("builder").levels["world.change"], "ask")
        self.assertEqual(old.get("genesis").levels["agora.status"], "tell")
        self.assertEqual(old.get("builder").budget, {"usd_per_day": None, "tasks_per_day": None}, "no v1 limits")

    def test_the_v2_charter_keeps_every_v1_grant_but_the_ones_the_owner_raised(self):
        """Each v1 grant has the same mode under v2, except what the owner raised on 2026-10-09 (DECISIONS 168: Builder's
        world.change at Do and tell me) and tidying, split into archiving (at Do and tell me) and leaving lists
        (always asks)."""
        v1 = json.loads((FIXTURES / "charter_v1.json").read_text(encoding="utf-8"))
        self.assertEqual(self.charter.source_version, 2)
        raised = {("builder", "world.change"): "allow"}
        split = {("correspondent", "mail.tidy"): {"mail.archive": "allow", "mail.unsubscribe": "ask"}}
        for contractor_id, grants in v1["grants"].items():
            now = self.charter.get(contractor_id).grants
            for capability, mode in grants.items():
                if (contractor_id, capability) in split:
                    for part, part_mode in split[contractor_id, capability].items():
                        self.assertEqual(now.get(part), part_mode, (contractor_id, part))
                    continue
                self.assertEqual(now.get(capability), raised.get((contractor_id, capability), mode),
                                 (contractor_id, capability))

    def test_builder_puts_small_world_changes_in_on_its_own_and_the_owner_can_take_that_back(self):
        """DECISIONS 160: world.merge at Do and tell me (automerge.py acts on it); world.change too since DECISIONS 168."""
        builder = self.charter.get("builder")
        self.assertEqual((builder.levels["world.merge"], builder.levels["world.change"]), ("tell", "tell"))
        self.assertEqual(self.charter.decide(builder, "world.merge"), charter_module.Decision("act", report=True))
        self.assertEqual(self.charter.capabilities["world.merge"]["risk"], "change")
        self.level("builder", "world.merge", "ask")
        self.assertEqual(self.charter.decide(self.charter.get("builder"), "world.merge").outcome, "ask")

    def test_the_lab_applies_its_passing_project_changes_on_its_own_and_the_owner_can_take_that_back(self):
        """DECISIONS 161: project.merge at Do and tell me (lab_merge.py acts on it); project.change too since 167."""
        lab = self.charter.get("lab")
        self.assertEqual((lab.levels["project.merge"], lab.levels["project.change"]), ("tell", "tell"))
        self.assertEqual(self.charter.decide(lab, "project.merge"), charter_module.Decision("act", report=True))
        self.assertEqual(self.charter.capabilities["project.merge"]["risk"], "change")
        self.level("lab", "project.merge", "ask")
        self.assertEqual(self.charter.decide(self.charter.get("lab"), "project.merge").outcome, "ask")

    def test_migrate_v1_maps_allow_ask_and_makes_publishing_always_ask(self):
        policy = {"capabilities": [{"id": "github.publish", "label": "Publish", "summary": "", "status": "active"},
                                   {"id": "web.read", "label": "Read the web", "summary": "", "status": "active"}],
                  "grants": {"builder": {"github.publish": "allow", "web.read": "allow"}}}
        v2 = migrate_v1(policy)
        self.assertEqual(v2["schema_version"], 2)
        self.assertEqual(v2["grants"]["builder"], {"github.publish": "ask", "web.read": "tell"})
        publish, web = v2["capabilities"]
        self.assertEqual((publish["risk"], publish["always_ask"]), ("outward", True))
        self.assertEqual((web["risk"], web["always_ask"]), ("change", False), "unknown: a change, as before")
        with self.assertRaises(ValueError):
            migrate_v1({"capabilities": [], "grants": {"builder": {"x": "sometimes"}}})

    # ---- the charter file's own checks ----

    def test_a_charter_cannot_let_an_outward_capability_act_on_its_own(self):
        policy = json.loads(charter_module.CHARTER_PATH.read_text(encoding="utf-8"))
        policy["grants"]["builder"]["github.publish"] = "tell"
        with mock.patch.object(charter_module, "CHARTER_PATH", self.write_charter(policy)):
            with self.assertRaisesRegex(ValueError, "always asks"):
                Charter()
        policy = json.loads(charter_module.CHARTER_PATH.read_text(encoding="utf-8"))
        next(c for c in policy["capabilities"] if c["id"] == "mail.unsubscribe")["always_ask"] = False
        with mock.patch.object(charter_module, "CHARTER_PATH", self.write_charter(policy)):
            with self.assertRaisesRegex(ValueError, "must always ask"):
                Charter()

    def test_always_ask_survives_a_grant_set_to_allow_by_hand(self):
        builder = self.charter.get("builder")
        builder.grants["github.publish"] = "allow"
        self.assertEqual(self.charter.decide(builder, "github.publish").outcome, "ask")

    # ---- levels in use ----

    def test_watch_reads_only(self):
        self.level("correspondent", "mail.read", "watch")
        self.level("correspondent", "memory.notebook", "watch")
        mailman = self.charter.get("correspondent")
        self.assertEqual(mailman.grants["mail.read"], "allow", "watching still reads")
        self.assertNotIn("memory.notebook", mailman.grants, "a draft is more than watching")
        self.assertNotIn("remember", [t["name"] for t in agent.tools_for(mailman, self.charter)])

    def test_suggest_files_a_suggestion_that_nothing_carries_out(self):
        started = []
        self.charter.register("task.start", lambda approval: started.append(approval["id"]))
        self.level("builder", "world.change", "suggest")
        builder = self.charter.get("builder")
        self.assertIn("propose_task", [t["name"] for t in agent.tools_for(builder, self.charter)])
        approval = self.charter.propose_task(builder, TASK)
        self.assertTrue(approval["suggestion"])
        self.assertEqual(approval["status"], "pending")
        result = self.charter.resolve(approval["id"], "approve")
        self.assertEqual(result["status"], "pending", "approving a suggestion carries nothing out")
        self.assertIn("may only suggest", result["error"])
        self.assertEqual(started, [])
        # Raised to "Do with my OK", the same request can be approved.
        self.level("builder", "world.change", "ask")
        self.assertEqual(self.charter.resolve(approval["id"], "approve")["status"], "approved")
        self.assertEqual(started, [approval["id"]])
        self.assertIn("suggest only", agent.SUGGEST_HOW)

    def test_tell_acts_and_reports_from_the_record(self):
        started = []
        self.charter.register("task.start", lambda approval: started.append(approval["id"]))
        self.level("builder", "world.change", "tell")
        approval = self.charter.propose_task(self.charter.get("builder"), TASK)
        self.assertEqual((approval["status"], approval["decided_by"]), ("approved", "charter"))
        self.assertEqual(started, [approval["id"]])
        [report] = reports.recent()
        self.assertEqual(report["id"], approval["report_id"])
        self.assertEqual((report["contractor_id"], report["capability"], report["read"]),
                         ("builder", "world.change", False))
        self.assertIn("Mason started “Warmer lamps” on its own", report["text"])
        self.assertIn("Do and tell me", report["text"])
        self.assertEqual(reports.snapshot()["unread"], 1)
        # In "while you were away" too, and marked read once seen.
        now = datetime.now(timezone.utc)
        news = digest(now - timedelta(hours=1), now + timedelta(seconds=5), [], self.home, [], [])
        self.assertIn(report["text"], [item["title"] for item in news["items"] if item["kind"] == "report"])
        self.assertEqual(reports.mark_read([report["id"]]), 1)
        self.assertEqual(reports.snapshot()["unread"], 0)

    def test_asking_reports_nothing(self):
        self.charter.register("task.start", lambda approval: None)
        self.level("builder", "world.change", "ask")
        approval = self.charter.propose_task(self.charter.get("builder"), TASK)
        self.assertEqual(approval["status"], "pending")
        self.charter.resolve(approval["id"], "approve")
        self.assertEqual(reports.recent(), [], "the user decided it: nothing to report")

    # ---- who may change levels ----

    def test_only_the_owner_changes_levels_and_budgets(self):
        for someone in ("builder", "genesis", "charter", ""):
            with self.assertRaises(NotTheOwner):
                self.charter.set_permissions([{"contractor_id": someone or "builder", "capability": "world.change",
                                               "level": "tell"}], by=someone)
            with self.assertRaises(NotTheOwner):
                self.charter.set_permissions([{"contractor_id": "builder", "budget": {"usd_per_day": 500}}],
                                             by=someone)
        self.assertFalse(self.charter.permissions_path.exists())
        self.assertEqual(self.charter.get("builder").levels["world.change"], "tell")

    def test_no_contractor_has_a_tool_that_reaches_levels_or_budgets(self):
        """Every grant at its highest level, every contractor: none of their tools (conversation, task, consult, mail)
        touches levels, budgets, the charter or the owner's settings file."""
        for contractor_id, contractor in self.charter.contractors.items():
            for capability in contractor.held:
                level = "ask" if charter_module.capability_risk(self.charter.capabilities[capability])[1] else "tell"
                if level == "ask" and self.charter.capabilities[capability]["risk"] not in \
                        charter_module.ASK_BUILT_RISKS:
                    level = "suggest"
                self.level(contractor_id, capability, level)
        names = set()
        for contractor in self.charter.contractors.values():
            names |= {t["name"] for t in agent.tools_for(contractor, self.charter)}
            names |= {t["name"] for t in tasks.lead_tools_for(contractor, self.charter)}
            names |= {t["name"] for t in consult.tools(contractor, self.charter, consult.READ_ONLY)}
            names |= {t["name"] for t in mail.tools_for(contractor, self.charter)}
        self.assertTrue(names)
        for name in names:
            for word in ("permission", "level", "budget", "charter", "grant", "trust"):
                self.assertNotIn(word, name.lower(), name)
        self.assertNotIn(charter_module.PERMISSIONS, json.dumps(sorted(names)))

    def test_the_page_sets_levels_only_within_what_the_charter_lets_it_hold(self):
        with self.assertRaisesRegex(ValueError, "only the charter itself"):
            self.level("builder", "mail.read", "watch")
        with self.assertRaisesRegex(ValueError, "always asks you first"):
            self.level("builder", "github.publish", "tell")
        with self.assertRaisesRegex(ValueError, "isn't built"):
            self.level("correspondent", "mail.read", "ask")
        with self.assertRaisesRegex(ValueError, "isn't a level"):
            self.level("builder", "world.change", "allow")
        with self.assertRaises(ValueError):
            self.charter.set_permissions([{"contractor_id": "builder", "budget": {"usd_per_day": -1}}], by="you")
        self.assertFalse(self.charter.permissions_path.exists(), "nothing written for a refusal")

    def test_changes_are_logged_with_who_when_and_old_to_new(self):
        changed = self.level("builder", "world.change", "ask")
        self.assertEqual(changed, [{"contractor_id": "builder", "capability": "world.change",
                                    "label": "Changes your world", "old": "tell", "new": "ask"}])
        self.charter.set_permissions([{"contractor_id": "builder", "budget": {"usd_per_day": 12.5}}], by="you")
        self.assertEqual(self.level("builder", "world.change", "ask"), [], "unchanged: nothing logged")
        log = [json.loads(line) for line in self.charter.permissions_log.read_text().splitlines()]
        self.assertEqual([(e["by"], e["via"], e.get("capability") or e.get("budget"), e["old"], e["new"]) for e in log],
                         [("you", "world", "world.change", "tell", "ask"), ("you", "world", "usd_per_day", 5.0, 12.5)])
        self.assertTrue(all(e["at"] for e in log))
        self.assertEqual(self.charter.permissions_history()[0]["budget"], "usd_per_day", "newest first")
        # Kept in AGORA_HOME, outside git, and read back by a fresh charter.
        self.assertTrue(str(self.charter.permissions_path).startswith(str(self.home)))
        again = Charter()
        self.assertEqual(again.get("builder").levels["world.change"], "ask")
        self.assertEqual(again.get("builder").budget["usd_per_day"], 12.5)

    def test_a_change_the_charter_cant_load_with_is_put_back(self):
        """Genesis reports to you, so it must keep messaging your phone: lowering that is refused, nothing written."""
        with self.assertRaisesRegex(ValueError, "Not changed"):
            self.level("genesis", "user.notify", "watch")
        self.assertFalse(self.charter.permissions_path.exists())
        self.assertEqual(self.charter.get("genesis").grants["user.notify"], "allow")
        self.assertFalse(self.charter.permissions_log.exists())

    def test_a_damaged_settings_file_falls_back_to_the_charter(self):
        self.charter.permissions_path.write_text(json.dumps({
            "levels": {"builder": {"github.publish": "tell", "world.change": "root", "memory.notebook": "watch"},
                       "lab": {"mail.read": "tell"}},
            "budgets": {"builder": {"usd_per_day": "lots"}}}))
        loaded = Charter()
        builder = loaded.get("builder")
        self.assertEqual(builder.grants["github.publish"], "ask", "always asks, whatever the file says")
        self.assertEqual(builder.grants["world.change"], "allow", "the charter's own level")
        self.assertNotIn("memory.notebook", builder.grants, "a valid entry still applies")
        self.assertNotIn("mail.read", loaded.get("lab").grants, "never more than the charter lets it hold")
        self.assertEqual(builder.budget["usd_per_day"], 5.0)

    # ---- budgets ----

    def test_a_reached_budget_stops_calls_and_tasks_and_says_so(self):
        self.charter.set_permissions([{"contractor_id": "builder", "budget": {"usd_per_day": 2,
                                                                              "tasks_per_day": 1}}], by="you")
        self.assertEqual(self.charter.budget_check("builder"), "")
        budgets.record("builder", 1.5)
        self.assertEqual(self.charter.budget_check("builder"), "")
        self.assertIn("reached today's budget: $2.10 of $2.00", self.charter.budget_check("builder", pending=0.6))
        budgets.record("builder", tasks=1)
        reached = self.charter.budget_check("builder", "task")
        self.assertIn("1 of 1 task started", reached)
        self.assertIn("Permissions page", reached)
        self.assertEqual(budgets.snapshot()["agents"]["builder"]["reached"], reached)
        # A task waiting for approval stays waiting, with the reason.
        runner = tasks.TaskRunner(mock.MagicMock(), self.charter, fake=True, on_approvals=mock.AsyncMock())
        runner.engine = mock.MagicMock(pick=lambda: "api")
        runner.runs.active_count = lambda contractor_id: 0
        with self.assertRaisesRegex(RetryLater, "reached today's budget"):
            runner.approve_start({"requested_by": "builder", "payload": dict(TASK)})
        # No limit (null) never refuses; a 0 budget refuses at once.
        self.charter.set_permissions([{"contractor_id": "builder", "budget": {"usd_per_day": None,
                                                                              "tasks_per_day": None}}], by="you")
        self.assertEqual(self.charter.budget_check("builder", "task"), "")
        self.charter.set_permissions([{"contractor_id": "correspondent", "budget": {"usd_per_day": 0}}], by="you")
        self.assertIn("$0.00 of $0.00", self.charter.budget_check("correspondent"))

    def test_spending_is_counted_where_it_happens(self):
        from agora_sidecar import oversight, spend
        from agora_sidecar.store import ContractorStore
        turn = spend.Turn()
        turn.add("claude-opus-5-5", {"input_tokens": 1_000_000})
        spend.record(ContractorStore("genesis"), "genesis", turn, "end_turn")
        oversight.record("checkins", 0.5)
        oversight.record("phone_chat", 9.0)  # a phone turn: already counted as a conversation turn
        self.assertEqual(budgets.today("genesis"), {"usd": 4.5, "tasks": 0})
        self.charter.set_permissions([{"contractor_id": "genesis", "budget": {"usd_per_day": 4}}], by="you")
        self.assertFalse(oversight.allowed("checkins"), "Genesis' own budget stops its check-ins too")


class ProtocolTests(unittest.IsolatedAsyncioTestCase):
    """The Permissions page's two steps over the world's connection, and a budget the conversation honours."""

    async def asyncSetUp(self):
        # Removed with the run's folder (support.py): the server's heartbeat may still write here as a test ends.
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        self.sidecar = Sidecar("secret", fake=True)
        self.server = await serve(self.sidecar.handle, "127.0.0.1", 0)
        self.url = f"ws://127.0.0.1:{self.server.sockets[0].getsockname()[1]}"

    async def asyncTearDown(self):
        self.server.close()
        await self.server.wait_closed()

    async def recv_until(self, ws, kind, state=None):
        while True:
            message = json.loads(await asyncio.wait_for(ws.recv(), timeout=3))
            if message["type"] == kind and (state is None or message.get("state") == state):
                return message

    async def join(self, ws):
        await ws.send(json.dumps({"type": "auth", "token": "secret"}))
        charter = await self.recv_until(ws, "charter")
        await self.recv_until(ws, "reports")
        return charter

    async def test_preview_then_confirm_from_the_same_world(self):
        async with connect(self.url) as ws, connect(self.url) as other:
            charter = await self.join(ws)
            await self.join(other)
            self.assertEqual(charter["schema_version"], 2)
            builder = next(c for c in charter["contractors"] if c["id"] == "builder")
            self.assertEqual(builder["levels"]["world.change"], "tell")
            self.assertEqual(builder["budget"], {"usd_per_day": 5.0, "tasks_per_day": 12})
            self.assertEqual(builder["preset"], "trusted")
            change = [{"contractor_id": "builder", "capability": "world.change", "level": "ask"}]
            await ws.send(json.dumps({"type": "permissions", "action": "preview", "changes": change}))
            preview = await self.recv_until(ws, "permissions", "preview")
            self.assertEqual(preview["changes"][0]["old"], "tell")
            self.assertEqual(self.sidecar.charter.get("builder").levels["world.change"], "tell", "nothing yet")
            # Another world can't confirm this one's preview, and a made-up token confirms nothing.
            for world, token in ((other, preview["token"]), (ws, "made-up")):
                await world.send(json.dumps({"type": "permissions", "action": "confirm", "token": token}))
                self.assertIn("expired", (await self.recv_until(world, "permissions", "refused"))["detail"])
            self.assertEqual(self.sidecar.charter.get("builder").levels["world.change"], "tell")
            # The token was spent by the other world's attempt: preview again, then confirm.
            await ws.send(json.dumps({"type": "permissions", "action": "preview", "changes": change}))
            preview = await self.recv_until(ws, "permissions", "preview")
            await ws.send(json.dumps({"type": "permissions", "action": "confirm", "token": preview["token"]}))
            for world in (ws, other):
                after = await self.recv_until(world, "charter")
                self.assertEqual(next(c for c in after["contractors"] if c["id"] == "builder")["grants"]
                                 ["world.change"], "ask")
                saved = await self.recv_until(world, "permissions", "saved")
                self.assertEqual(saved["history"][0]["new"], "ask")
            await ws.send(json.dumps({"type": "permissions", "action": "preview", "changes": change}))
            self.assertEqual((await self.recv_until(ws, "permissions"))["state"], "unchanged")

    async def test_a_reached_budget_refuses_the_conversation_plainly(self):
        async with connect(self.url) as ws:
            await self.join(ws)
            await ws.send(json.dumps({"type": "permissions", "action": "preview",
                                      "changes": [{"contractor_id": "correspondent", "budget": {"usd_per_day": 0}}]}))
            preview = await self.recv_until(ws, "permissions", "preview")
            await ws.send(json.dumps({"type": "permissions", "action": "confirm", "token": preview["token"]}))
            await self.recv_until(ws, "permissions", "saved")
            await ws.send(json.dumps({"type": "say", "contractor_id": "correspondent", "text": "hi", "request_id": "r1"}))
            error = await self.recv_until(ws, "error")
            self.assertEqual(error["request_id"], "r1")
            self.assertIn("Mailman has reached today's budget", error["message"])
            budget = budgets.snapshot()
            self.assertTrue(budget["agents"]["correspondent"]["reached"])


if __name__ == "__main__":
    unittest.main()
