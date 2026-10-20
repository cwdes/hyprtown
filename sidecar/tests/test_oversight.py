"""Genesis' daily caps on what it spends on its own initiative (oversight.py)."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import json
import os
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

from agora_sidecar import budgets, oversight
from agora_sidecar.store import agora_home


class OversightTests(unittest.TestCase):
    def setUp(self):
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")

    def test_defaults_and_shared_oversight_cap(self):
        self.assertEqual(oversight.caps(), {"oversight": 1.0, "phone_chat": 3.0, "rounds": 0.5})
        self.assertTrue(oversight.allowed("checkins", day="2026-10-01"))
        oversight.record("checkins", 0.6, day="2026-10-01")
        oversight.record("triage", 0.5, day="2026-10-01")
        # Check-ins and triage share one cap, now spent; the phone chat has its own.
        self.assertFalse(oversight.allowed("checkins", day="2026-10-01"))
        self.assertFalse(oversight.allowed("triage", day="2026-10-01"))
        self.assertTrue(oversight.allowed("phone_chat", day="2026-10-01"))
        # A new local day starts fresh.
        self.assertTrue(oversight.allowed("checkins", day="2026-10-02"))
        report = oversight.today(day="2026-10-01")
        self.assertEqual(report["spent"], {"oversight": 1.1, "phone_chat": 0.0, "rounds": 0.0})
        self.assertEqual(report["left"], {"oversight": 0.0, "phone_chat": 3.0, "rounds": 0.5})
        self.assertEqual(report["by_purpose"]["checkins"], {"usd": 0.6, "calls": 1})

    def test_caps_are_validated_and_zero_turns_a_purpose_off(self):
        self.assertEqual(oversight.set_caps({"phone_chat": 0, "oversight": -1, "nonsense": 5, }),
                         {"oversight": 1.0, "phone_chat": 0.0, "rounds": 0.5})
        self.assertFalse(oversight.allowed("phone_chat"))
        self.assertEqual(oversight.set_caps({"oversight": 2.5, "phone_chat": float("nan")})["oversight"], 2.5)
        self.assertEqual(oversight.set_caps({"oversight": True})["oversight"], 2.5)
        self.assertEqual(oversight.set_caps({"oversight": 51})["oversight"], 2.5)
        self.assertFalse(oversight.allowed("unknown purpose"))

    def test_damaged_files_fall_back_to_defaults_and_bad_amounts_are_not_counted(self):
        (agora_home() / oversight.SETTINGS).write_text("{not json")
        (agora_home() / oversight.LEDGER).write_text(json.dumps({"2026-10-01": {"checkins": {"usd": "lots"}}}))
        self.assertEqual(oversight.caps(), oversight.DEFAULT_CAPS)
        self.assertEqual(oversight.spent("oversight", day="2026-10-01"), 0.0)
        oversight.record("checkins", float("inf"), day="2026-10-01")
        oversight.record("checkins", -1, day="2026-10-01")
        oversight.record("nonsense", 1, day="2026-10-01")
        self.assertEqual(oversight.spent("oversight", day="2026-10-01"), 0.0)
        oversight.record("checkins", 0.25, day="2026-10-01")
        self.assertEqual(oversight.spent("oversight", day="2026-10-01"), 0.25)

    def test_old_days_are_dropped(self):
        for day in range(1, 31):
            oversight.record("triage", 0.01, day=f"2026-08-{day:02d}")
        for day in range(1, 32):
            oversight.record("triage", 0.01, day=f"2026-09-{day:02d}" if day <= 30 else "2026-10-01")
        ledger = json.loads((agora_home() / oversight.LEDGER).read_text())
        self.assertEqual(len(ledger), oversight.KEEP_DAYS)
        self.assertNotIn("2026-08-01", ledger)
        self.assertIn("2026-10-01", ledger)


class OversightCallsTests(unittest.TestCase):
    def setUp(self):
        self.home = tempfile.mkdtemp(prefix="agora-test-")
        os.environ["AGORA_HOME"] = self.home

    def lines(self):
        path = agora_home() / oversight.CALLS
        return [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []

    def test_record_writes_one_line_with_model_and_ref(self):
        at = datetime(2026, 10, 1, 12, 0, tzinfo=timezone.utc)
        oversight.record("triage", 0.02, model="claude-test", ref="q-1", at=at)
        oversight.record("checkins", 0.01, model="x" * 65, ref=7)
        lines = self.lines()
        self.assertEqual(len(lines), 2)
        self.assertEqual(lines[0], {"at": at.isoformat(), "date": lines[0]["date"], "purpose": "triage",
                                    "usd": 0.02, "calls": 1, "model": "claude-test", "ref": "q-1"})
        self.assertEqual((lines[1]["model"], lines[1]["ref"]), ("", ""))
        # Positional use as committed still works, and still counts.
        oversight.record("phone_chat", 0.5, 1, "2026-10-01")
        self.assertEqual(oversight.spent("phone_chat", "2026-10-01"), 0.5)
        self.assertEqual(len(self.lines()), 3)
        # Nothing counted for an unknown purpose or a bad amount, in either file.
        oversight.record("nonsense", 1.0)
        oversight.record("triage", float("nan"))
        self.assertEqual(len(self.lines()), 3)
        # Nothing written outside AGORA_HOME.
        self.assertTrue(all(str(path).startswith(self.home) for path in Path(self.home).rglob("*")))
        self.assertEqual(sorted(path.name for path in Path(self.home).iterdir()),
                         sorted([oversight.LEDGER, oversight.CALLS, budgets.LEDGER]))  # + Genesis' daily budget

    def test_between_is_exact_across_days_and_excludes_until(self):
        start = datetime(2026, 9, 30, 22, 0, tzinfo=timezone.utc)
        oversight.record("checkins", 0.1, day="2026-09-30", ref="r1", at=start - timedelta(seconds=1))
        oversight.record("checkins", 0.2, day="2026-09-30", ref="r1", at=start)
        oversight.record("triage", 0.3, day="2026-10-01", ref="q1", at=start + timedelta(hours=3))
        oversight.record("phone_chat", 0.4, 2, "2026-10-01", ref="phone", at=start + timedelta(hours=4))
        report = oversight.between(start, start + timedelta(hours=4))
        self.assertEqual(report["usd"], 0.5)
        self.assertEqual(report["calls"], 2)
        self.assertEqual(report["by_purpose"]["checkins"], {"usd": 0.2, "calls": 1})
        self.assertEqual(report["by_purpose"]["triage"], {"usd": 0.3, "calls": 1})
        self.assertEqual(report["by_purpose"]["phone_chat"], {"usd": 0.0, "calls": 0})
        self.assertEqual(oversight.between(start, start + timedelta(hours=5))["calls"], 4)

    def test_a_torn_line_is_skipped_and_the_next_record_starts_its_own_line(self):
        at = datetime(2026, 10, 1, 12, 0, tzinfo=timezone.utc)
        oversight.record("triage", 0.1, at=at)
        with (agora_home() / oversight.CALLS).open("a") as handle:
            handle.write('{"at": "2026-10-01T12:00:01+00:00", "purp')
        self.assertEqual(oversight.between(at, at + timedelta(hours=1))["calls"], 1)
        with (agora_home() / oversight.CALLS).open("a") as handle:
            handle.write('{"torn": ')
        oversight.record("triage", 0.2, at=at + timedelta(minutes=1))
        self.assertEqual(oversight.between(at, at + timedelta(hours=1))["usd"], 0.3)

    def test_old_calls_are_trimmed_with_the_ledger(self):
        at = datetime(2026, 7, 1, 12, 0, tzinfo=timezone.utc)
        oversight.record("triage", 0.01, day="2026-07-01", at=at)
        start = datetime(2026, 8, 1)
        for offset in range(oversight.KEEP_DAYS):
            day = start + timedelta(days=offset)
            oversight.record("triage", 0.01, day=day.date().isoformat(), at=day)
        dates = {line["date"] for line in self.lines()}
        self.assertNotIn("2026-07-01", dates)
        self.assertEqual(len(dates), oversight.KEEP_DAYS)
        self.assertEqual(oversight.between(at, at + timedelta(days=1))["calls"], 0)

    def test_snapshot_is_today_with_a_type(self):
        snapshot = oversight.snapshot()
        self.assertEqual(snapshot.pop("type"), "genesis")
        self.assertEqual(snapshot, oversight.today())


if __name__ == "__main__":
    unittest.main()
