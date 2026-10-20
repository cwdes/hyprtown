"""Genesis knows the agora: its structure only, never anyone's conversations or notebooks, and only with the grant.

No network: the offline model and a throwaway home for every test."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import dataclasses
import os
import tempfile
import unittest
import unittest.mock

os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")

from agora_sidecar.agent import ClaudeAgent, FakeAgent, context_message, run_tool_async, tools_for
from agora_sidecar.charter import Charter
from agora_sidecar.roster import Roster
from agora_sidecar.runs import Runs
from agora_sidecar.store import ContractorStore
from test_sidecar import ScriptedClient, message

SECRET = "SENTINEL"  # in everything private below; none of it may reach the status


async def quiet(_):
    pass


class RosterTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        self.charter = Charter()
        support.ask_first(self.charter, "builder", "world.change")  # a task that waits for the user is planted
        self.runs = Runs(quiet)
        self.roster = Roster(self.charter, self.runs)
        self.genesis = self.charter.get("genesis")

    async def plant(self):
        """Something private everywhere: each contractor's conversation and notebook, the drafts and the brief
        behind waiting approvals, a running task whose plan, change and report say more than their summaries,
        and a failed task."""
        for contractor_id in self.charter.contractors:
            store = ContractorStore(contractor_id)
            store.append_messages([{"role": "user", "content": f"{SECRET} said to {contractor_id}"},
                                   {"role": "system", "content": f"{SECRET} context"},
                                   {"role": "assistant", "content": [{"type": "text", "text": f"{SECRET} reply"}]}])
            store.remember(f"{SECRET} noted by {contractor_id}")
        self.charter.propose_contractor(self.genesis, {
            "name": "Coach", "role": "Fitness planning", "description": "Plans workouts.",
            "persona": f"You are encouraging. {SECRET} persona", "capabilities": ["memory.notebook"],
            "reason": f"The user told Genesis {SECRET}."})
        self.charter.propose_task(self.charter.get("builder"), {
            "title": "Warmer lamps", "brief": f"Make the plaza lamps warmer. {SECRET} brief", "budget_usd": 1.0})
        run = await self.runs.begin("builder", "task", "Fireplace light fix", brief=f"{SECRET} run brief",
                                    budget_usd=2.0)
        for event in (
                {"type": "lead.state", "state": "overseeing", "detail": "Waiting for helpers"},
                {"type": "helper.spawned", "helper_id": "h1", "role": "surveyor", "label": "Surveyor", "bench": 0},
                {"type": "helper.spawned", "helper_id": "h2", "role": "glazier", "label": "Glazier", "bench": 1},
                {"type": "helper.state", "helper_id": "h1", "state": "done", "detail": "Report ready"},
                {"type": "helper.state", "helper_id": "h2", "state": "working",
                 "detail": "Editing scripts/nordic/interiors/home_wing.gd"},
                {"type": "artifact.created", "id": "a1", "helper_id": "", "kind": "plan", "title": "Plan",
                 "body": f"{SECRET} plan"},
                {"type": "artifact.created", "id": "a2", "helper_id": "h1", "kind": "report",
                 "title": "Surveyor's report", "body": "The hearth light is too dim. " + "It is set far below the "
                 "sun. " * 20 + f"{SECRET} at the end of the report"},
                {"type": "artifact.created", "id": "a3", "helper_id": "", "kind": "diff", "title": "Change",
                 "body": f"+ {SECRET} diff"},
                {"type": "run.usage", "usage": {"spent_usd": 0.37, "limit_usd": 2.0, "calls": 6}}):
            await self.runs.emit(run, event)
        failed = await self.runs.begin("builder", "task", "Wandering figures", brief=f"{SECRET} brief", budget_usd=1.0)
        await self.runs.emit(failed, {"type": "run.finished", "status": "failed",
                                      "detail": "The task's budget of $1.00 is used up ($1.02)."})
        return run

    def assertPrivate(self, text: str) -> None:
        at = text.find(SECRET)
        self.assertEqual(at, -1, f"private text reached the status: …{text[max(0, at - 80):at + 40]}…")

    def every_view(self) -> list[str]:
        views = [self.roster.read("")[0], self.roster.line()]
        views += [self.roster.read(contractor_id)[0] for contractor_id in self.charter.contractors]
        return views + [self.roster.read(run_id)[0] for run_id in self.runs.snapshots]

    async def test_no_grant_no_tool(self):
        def tools(contractor):
            return [tool["name"] for tool in tools_for(contractor, self.charter)]

        store = ContractorStore("genesis")
        self.assertIn("agora_status", tools(self.genesis))
        self.assertIn("Hyprtown now", context_message(self.genesis, self.charter, store, agora=self.roster.line))
        self.assertFalse((await run_tool_async(self.genesis, self.charter, store, "agora_status", {},
                                               self.roster)).is_error)
        self.assertTrue((await run_tool_async(self.genesis, self.charter, store, "agora_status", {"focus": ["x"]},
                                              self.roster)).is_error)
        # "ask" isn't "allow": asking before each read isn't built, so nothing is read.
        asks = dataclasses.replace(self.genesis, grants={**self.genesis.grants, "agora.status": "ask"})
        others = [self.charter.get("builder"), self.charter.get("correspondent"), asks]
        for contractor in others:
            self.assertNotIn("agora_status", tools(contractor))
            result = await run_tool_async(contractor, self.charter, store, "agora_status", {}, self.roster)
            self.assertTrue(result.is_error, contractor.id)
            self.assertNotIn("Contractors:", result.text)
            context = context_message(contractor, self.charter, store, agora=self.roster.line)
            self.assertNotIn("Hyprtown now", context)

    async def test_the_status_never_holds_conversations_notebooks_or_private_text(self):
        await self.plant()
        views = self.every_view()
        for view in views:
            self.assertPrivate(view)
        overview, builder = views[0], self.roster.read("Builder")[0]
        # What it may know is there: the structure, the work and its summaries.
        self.assertIn("Changes your world (asks the user first)", overview)
        self.assertIn("Fireplace light fix", overview)
        self.assertIn("used up ($1.02)", overview)
        self.assertIn("Genesis asks: Create Coach, Fitness planning", overview)
        self.assertIn("Mason asks: Start work: Warmer lamps", overview)
        self.assertIn("Glazier working (Editing scripts/nordic/interiors/home_wing.gd)", builder)
        self.assertIn("Surveyor's report: The hearth light is too dim.", builder)
        self.assertIn("$0.37 of $2.00", builder)
        # The reporting lines, as the charter's org chart draws them.
        self.assertIn("Genesis, World organizer; reports to the user;", overview)
        self.assertIn("; reports to Genesis;", builder)
        self.assertEqual(overview.count("; reports to Genesis;"), 3, "Builder, the Mailman and the Analyst")
        self.assertLess(len(overview), 4200, "a few hundred tokens, for four contractors (each grant's label listed) "
                        "and two waiting requests (each with its id, kind and age)")

    async def test_the_offline_model_answers_from_the_status(self):
        await self.plant()
        agent = FakeAgent(self.charter, runs=self.runs)

        async def ask(contractor_id, text):
            said = []

            async def emit(event):
                said.append(event.get("text", ""))

            await agent.turn(self.charter.get(contractor_id), ContractorStore(contractor_id), text, emit)
            return "".join(said)

        who = await ask("genesis", "Who does what?")
        self.assertIn("Mason (builder), Construction agency; reports to Genesis; founding", who)
        self.assertIn("Reads your email (on its own)", who)
        how = await ask("genesis", "How's Builder doing?")
        self.assertIn("“Fireplace light fix”", how)
        self.assertIn("Glazier working", how)
        self.assertIn("Wandering figures", how)
        self.assertPrivate(who + how)
        self.assertIn("Not permitted", await ask("builder", "Who does what?"))

        # The live agent hands the model the same status, and the one line in its context.
        live = ClaudeAgent(self.charter, runs=self.runs)
        live.client = ScriptedClient(
            message([{"type": "tool_use", "id": "toolu_1", "name": "agora_status", "input": {"focus": "builder"}}],
                    "tool_use"),
            message([{"type": "text", "text": "Builder's crew is on the fireplace."}], "end_turn"))
        await live.turn(self.genesis, ContractorStore("genesis"), "How's Builder doing?", quiet)
        first, second = live.client.requests
        self.assertIn("agora_status", [tool["name"] for tool in first["tools"]])
        context = first["messages"][-1]["content"]
        self.assertIn("Hyprtown now: Mason is working on “Fireplace light fix”", context)
        [result] = second["messages"][-1]["content"]
        self.assertEqual((result["tool_use_id"], result["is_error"]), ("toolu_1", False))
        self.assertIn("Glazier working", result["content"])

    async def test_each_waiting_card_is_named_with_where_it_can_be_decided(self):
        # 14 Oct, 00:42: told only "1 request waits for the user", Genesis said the More room card had been resolved.
        from agora_sidecar.roster import where_words
        approval = self.charter.propose_task(self.charter.get("builder"), {
            "title": "Warmer lamps", "brief": "Make the plaza lamps warmer.", "budget_usd": 1.0})
        self.roster.where = lambda a: where_words(paired=True, phone_decides=True)
        line = self.roster.line()
        self.assertIn(f"Mason asks: Start work: Warmer lamps (today", line)
        self.assertIn(f", {approval['id']}, task.start, waiting 0 min); decided: in the world (Work, or the "
                      "asker's nameplate); or the phone's buttons (not sent yet", line)
        self.assertIn("read agora_status again before saying one was decided", line)

    async def test_a_change_going_in_on_its_own_is_still_under_way_and_only_a_card_waits_for_review(self):
        # 16 Oct: "The agora now: nothing is running …; latest outcome: Mason's “Fix the lamps”, ready for the user's
        # review", while the change was still being applied on its own with no card; Genesis told the owner it was done
        # and waiting on them.
        run = await self.runs.begin("builder", "task", "Fix the lamps", brief="Lamps")
        await self.runs.emit(run, {"type": "run.review", "review": {"summary": "Moved them.", "sha": "abc1234"}})
        await self.runs.emit(run, {"type": "run.finished", "status": "completed",
                                   "detail": "Mason is applying it on its own."})
        line = self.roster.line()
        self.assertIn("is working on “Fix the lamps”", line)
        self.assertNotIn("ready for the user's review", line)
        self.charter.request_merge(self.charter.get("builder"), {"run_id": run["id"], "title": "Fix the lamps",
                                                                 "summary": "Moved them.", "sha": "abc1234"})
        self.assertIn("“Fix the lamps” (" + run["id"] + ") is finished and ready for the user's review",
                      self.roster.read("")[0])

    async def test_a_desks_runs_show_unless_its_data_is_sensitive(self):
        # Every Noticer run read "a task on rain-map (its details stay at its desk)", a desk with nothing
        # sensitive; the Lab's and a sensitive desk's stay counts and states only.
        desks = {"open-stats": {"name": "open-stats", "readable": {"sensitive": False}},
                 "secret-stats": {"name": "secret-stats", "readable": {"sensitive": True}}}
        for project in desks:
            run = await self.runs.begin("noticer", "lab", f"{project}: {SECRET if 'secret' in project else 'Gauge map'}"
                                        " files", project=project)
            await self.runs.emit(run, {"type": "run.finished", "status": "completed", "detail": "Merged."})
        with unittest.mock.patch("agora_sidecar.projects.entry", desks.get), \
                unittest.mock.patch("agora_sidecar.projects.private_agent", lambda agent: False):
            overview = self.roster.read("")[0]
        self.assertIn("“open-stats: Gauge map files”", overview)
        self.assertIn("“a task on secret-stats (its details stay at its desk)”", overview)
        self.assertPrivate(overview)

    async def test_earlier_turns_replay_their_context_cut_short_and_stay_cacheable(self):
        # Genesis' history was two thirds replayed context blocks ($0.24 a phone reply): only the newest goes whole.
        live = ClaudeAgent(self.charter, runs=self.runs)
        thought = {"type": "thinking", "thinking": "", "signature": "c2ln"}
        live.client = ScriptedClient(*(message([thought, {"type": "text", "text": said}], "end_turn")
                                       for said in ("One.", "Two.", "Three.")))
        store = ContractorStore("genesis")
        for text in ("first", "second", "third"):
            await live.turn(self.genesis, store, text, quiet)
        second, third = live.client.requests[1:]
        contexts = [m["content"] for m in third["messages"] if m["role"] == "system"]
        self.assertTrue(contexts[-1].startswith("Current context (from the Hyprtown server"))
        self.assertEqual([c.split(":")[0] for c in contexts[:-1]], ["Earlier context (from the Hyprtown server), "
                                                                    "superseded by the newest one"] * 2)
        self.assertIn("Today is", contexts[0])
        blocks = [b for m in third["messages"] if isinstance(m["content"], list) for b in m["content"]]
        self.assertNotIn("thinking", [b.get("type") for b in blocks])  # a cut context drops the reasoning after it
        # Byte for byte what the second turn sent, through the owner's words that opened it: the cache's prefix.
        opened = next(n for n, m in enumerate(second["messages"]) if m["role"] == "user" and m["content"][0]["text"]
                      == "second")
        def unmarked(messages):  # a cache mark isn't part of the prefix
            return [{**m, "content": [{k: v for k, v in b.items() if k != "cache_control"} for b in m["content"]]}
                    if isinstance(m["content"], list) else m for m in messages]

        self.assertEqual(unmarked(third["messages"][:opened + 1]), unmarked(second["messages"][:opened + 1]))
        marked = [b["text"] for b in blocks if b.get("cache_control")]
        self.assertEqual(marked, ["second", "third"])
        self.assertEqual(len(store.load_messages()), 9, "the transcript itself keeps every turn as it was")


if __name__ == "__main__":
    unittest.main()
