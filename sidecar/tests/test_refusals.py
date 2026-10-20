"""Usability round 1 (docs/research/usability.md, fixes 5 and 8): a refusal says, from the charter, what the capability is
in plain words and who holds it, so the model and the world can say who can help; it still starts with the exact
sentence every check reads ("Not permitted: X does not hold Y."), and it grants nothing.

No network and no model: the charter is the checked-in one, in a throwaway AGORA_HOME."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import os
import tempfile
import unittest

os.environ.setdefault("AGORA_HOME", tempfile.gettempdir())  # replaced per test, before anything reads it

from agora_sidecar.agent import run_tool_async
from agora_sidecar.charter import Charter
from agora_sidecar.mail import MailDesk
from agora_sidecar.refusals import holders, names, not_held
from agora_sidecar.store import ContractorStore


class RefusalTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        home = tempfile.TemporaryDirectory(prefix="agora-test-")
        self.addCleanup(home.cleanup)
        os.environ["AGORA_HOME"] = home.name
        self.charter = Charter()

    async def publish(self, _message):
        pass

    async def test_the_mailman_asked_for_todays_important_mail_points_to_genesis(self):
        mailman = self.charter.get("correspondent")
        desk = MailDesk(self.charter, True, self.publish)
        result = await run_tool_async(mailman, self.charter, ContractorStore("correspondent"), "important_mail", {},
                                      mail=desk, turn={})
        self.assertTrue(result.is_error)
        self.assertTrue(result.text.startswith("Not permitted: Mailman does not hold mail.brief"), result.text)
        self.assertIn("(Knows today's important mail)", result.text)
        self.assertIn("Genesis can do this: the user could ask Genesis.", result.text)

    def test_nobody_else_holding_it_says_only_the_user_can_grant_it(self):
        builder = self.charter.get("builder")
        others = holders(self.charter, "world.change", builder)
        self.assertEqual(others, [])
        text = not_held(self.charter, self.charter.get("genesis"), "world.change")
        self.assertIn("Mason can do this: the user could ask Mason.", text)
        text = not_held(self.charter, builder, "world.change")
        self.assertIn("No contractor holds it; only the user can grant it, by changing the charter.", text)

    def test_the_words_change_nothing(self):
        mailman = self.charter.get("correspondent")
        grants = dict(mailman.grants)
        not_held(self.charter, mailman, "mail.brief")
        self.assertEqual(self.charter.get("correspondent").grants, grants)
        self.assertIsNone(self.charter.active(mailman, "mail.brief"))

    def test_names(self):
        people = [self.charter.get(cid) for cid in ("genesis", "builder", "correspondent")]
        self.assertEqual(names(people[:1]), "Genesis")
        self.assertEqual(names(people[:2]), "Genesis and Mason")
        self.assertEqual(names(people), "Genesis, Mason and Mailman")


if __name__ == "__main__":
    unittest.main()
