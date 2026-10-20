import support  # noqa: F401  (first: keeps every temporary folder in one removable place)
import unittest

from agora_sidecar.charter import Charter
from agora_sidecar.automerge import asks_undo
from agora_sidecar.display_names import shown, shown_snapshot
from agora_sidecar.voice import address


class DisplayNameTests(unittest.TestCase):
    def test_the_charters_wording_is_shown_as_mailman(self):
        self.assertEqual(shown("from the Correspondent's desk"), "from Mailman's desk")
        self.assertEqual(shown("for the Correspondent the server asks"), "for Mailman the server asks")

    def test_the_snapshot_is_renamed_and_the_charter_is_not(self):
        charter = Charter()
        snapshot = shown_snapshot(charter.snapshot())
        text = " ".join(c["summary"] for c in snapshot["capabilities"])
        self.assertNotIn("Correspondent", text)
        self.assertIn("Mailman", text)
        self.assertIn("Correspondent", " ".join(c["summary"] for c in charter.capabilities.values()))
        self.assertIn("correspondent", snapshot["org"]["lines"])
        self.assertNotIn("Builder", text)
        self.assertIn("The Mason asks during an approved task", text)
        self.assertIn("a task for the Mason (ask_builder)", text)  # any report can be asked since DECISIONS 168


class MasonTests(unittest.TestCase):
    """Builder is shown as the Mason; its id stays `builder` and "Builder" still reaches it."""

    def test_the_display_name_is_the_mason_and_the_id_stays(self):
        builder = Charter().get("builder")
        self.assertEqual(builder.name, "Mason")
        self.assertEqual(shown("Builder asks. For now only Builder's work"), "The Mason asks. For now only the Mason's work")

    def test_mason_and_the_former_name_both_address_it(self):
        names = address.names_of(Charter().contractors.values())
        for said in ("Mason, is the jetty done?", "Hey the Mason, what's new", "Is it ready, Mason?",
                     "Builder, what can you do?", "is it ready, Builder?"):
            self.assertEqual(address.resolve(said, names), address.Addressed("builder", "named"), said)
        self.assertEqual(address.resolve("ask the Mason to fix it", names), address.Addressed(None, ""))
        for said in ("Mason, undo that", "the Mason, undo that", "Builder, undo that"):
            self.assertTrue(asks_undo(said, "Mason"), said)


if __name__ == "__main__":
    unittest.main()
