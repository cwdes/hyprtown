"""Genesis' org manifest can't lie: it covers every agent in the charter's org, and every tool it names is one that
agent (or Genesis, for giving it work) is really offered."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import os
import tempfile
import unittest

from agora_sidecar import org_manifest
from agora_sidecar.agent import capability_brief, tools_for
from agora_sidecar.charter import Charter


class OrgManifestTests(unittest.TestCase):
    def setUp(self):
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        self.charter = Charter()

    def test_it_covers_the_org_and_names_only_real_tools(self):
        found = org_manifest.manifest(self.charter)
        self.assertEqual({agent["id"] for agent in found["agents"]}, set(self.charter.org))
        offered = lambda cid: {t["name"] for t in tools_for(self.charter.get(cid), self.charter)}  # noqa: E731
        genesis = offered("genesis")
        for agent in found["agents"]:
            self.assertLessEqual(set(agent["tools"]), offered(agent["id"]), agent["id"])
            self.assertLessEqual({s["id"] for s in agent["skills"]}, set(self.charter.get(agent["id"]).held))
            reach = agent.get("reach", {})
            self.assertLessEqual(set(reach.get("ask", {}).get("reads", [])), offered(agent["id"]), agent["id"])
            self.assertLessEqual(set(reach.get("assign", {}).get("tools", [])), genesis, agent["id"])
        text = org_manifest.text(self.charter)
        self.assertLess(len(text), 6000)  # about 1.5k tokens at most, in Genesis' cached prompt
        self.assertIn(text, capability_brief(self.charter.get("genesis"), self.charter))

    def test_a_desk_agent_s_work_is_in_its_own_project_s_words(self):
        # Genesis once read a desk agent's work in the Lab's words ("Claude Code tasks on the owner's data project").
        import json
        from pathlib import Path
        from agora_sidecar import projects
        from test_project_desks import RUBRIC
        root = Path(tempfile.mkdtemp(prefix="tiny-tool-"))
        projects.register(self.charter, projects.check_entry(projects.draft_from_rubric(
            RUBRIC.format(path=root), "tiny-tool")), "Tinker works on Tiny Tool.", "apr_test")
        found = {a["id"]: a for a in org_manifest.manifest(self.charter)["agents"]}
        self.assertNotIn("data project", json.dumps(found["tinker"]))
        self.assertIn("Tiny Tool", found["tinker"]["reach"]["assign"]["does"])
        self.assertIn("data project", found["lab"]["reach"]["assign"]["does"], "the Lab keeps its own words")
        brief = capability_brief(self.charter.get("tinker"), self.charter)
        # DECISIONS 215: the desk and Genesis plan by its runs' fan-out, and neither asks for a proof script.
        self.assertEqual((found["tinker"]["subagents"], found["lab"]["subagents"]), (6, 0))
        self.assertIn("Fan-out: each of its Claude Code runs may start up to 6 subagents", org_manifest.text(self.charter))
        self.assertIn("never 'show proof'", org_manifest.text(self.charter))
        self.assertIn("may start up to 6 subagents", brief)
        self.assertIn("Never plan a script to prove the work", brief)
        # DECISIONS 214, 220: its runs research the web, so neither it nor Genesis is told "no web".
        self.assertEqual((found["tinker"]["web"], found["lab"]["web"]), (True, False))
        self.assertIn("Web research: its Claude Code runs may search the web", org_manifest.text(self.charter))
        self.assertNotIn("no web, email", brief)
        self.assertIn("research belongs in a job", brief)  # the conversation has no web tool (227 wording)

    def test_what_genesis_asks_or_assigns_follows_each_agents_own_grants(self):
        # Batch 1 (DECISIONS 202): the Mailman's consult reads its mail and its job drafts and sets mail watches,
        # each only while its own grant allows; take a grant away and the manifest and the job's tools drop it.
        from agora_sidecar import jobs
        found = {a["id"]: a for a in org_manifest.manifest(self.charter)["agents"]}
        self.assertNotIn("read_mail", found["builder"]["reach"]["ask"]["reads"])
        self.assertIn("foia_cases", found["correspondent"]["reach"]["ask"]["reads"])
        mailman_may = " ".join(found["correspondent"]["reach"]["assign"]["may"])
        self.assertIn("draft", mailman_may)
        self.assertIn("mail watch", mailman_may)
        self.assertIn("for=claude_code", org_manifest.text(self.charter))
        support.ask_first(self.charter, "correspondent", "mail.draft", "owner.watch")
        import json  # Never (deny) where asking first isn't built: the owner's page allows that for reads and drafts.
        stored = json.loads(self.charter.permissions_path.read_text(encoding="utf-8"))
        for who, levels in stored["levels"].items():
            stored["levels"][who] = {capability: "deny" for capability in levels}
        self.charter.permissions_path.write_text(json.dumps(stored), encoding="utf-8")
        charter = Charter()
        found = {a["id"]: a for a in org_manifest.manifest(charter)["agents"]}
        mailman_may = " ".join(found["correspondent"]["reach"]["assign"]["may"])
        self.assertNotIn("draft", mailman_may)
        self.assertNotIn("mail watch", mailman_may)
        offered = {t["name"] for t in jobs.look_tools(charter, charter.get("correspondent"))}
        self.assertFalse(offered & {"draft_email", "watch"})


if __name__ == "__main__":
    unittest.main()
