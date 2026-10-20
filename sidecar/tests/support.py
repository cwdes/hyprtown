"""Shared by the test modules: every temporary folder a test run makes lands inside one folder for that run,
removed when the run ends. Each test module imports this first, before anything calls `tempfile`.

The suite used to leave every run's Agora homes, throwaway repositories and full clones of the repository
behind in the temp folder: tens of gigabytes over a day of runs, until the disk filled."""
import atexit
import os
import shutil
import tempfile

RUN_ROOT = tempfile.mkdtemp(prefix="agora-tests-")
# Python's own temp files and folders, and the programs the tests start (git, uv, Godot), all use it.
tempfile.tempdir = RUN_ROOT
os.environ["TMPDIR"] = RUN_ROOT
atexit.register(shutil.rmtree, RUN_ROOT, True)


def ask_first(charter, contractor_id: str, *capabilities: str) -> None:
    """For a test about a request that waits for the owner: these capabilities at Do with my OK for this contractor, as
    the owner's Permissions page would set them (AGORA_HOME/permissions.json, kept across the charter's reloads). The
    founding agents' defaults are Do and tell me since DECISIONS 168, so their tasks start on their own."""
    import json
    path = charter.permissions_path
    stored = json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}
    levels = stored.setdefault("levels", {}).setdefault(contractor_id, {})
    for capability in capabilities:
        levels[capability] = "ask"
    path.write_text(json.dumps(stored), encoding="utf-8")
    charter.reload()
