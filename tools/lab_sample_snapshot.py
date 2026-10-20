"""Print the Project Lab's `lab` message for the offline test server's sample project (data/lab_sample: every name and
number invented), for pictures (tools/shot.gd --lab=FILE). Never reads the owner's project.

    uv run --project sidecar python tools/lab_sample_snapshot.py [--running] > .local/lab.json

--running adds a made-up task under way (its card on the board), labelled as the sample it is.
"""
import json
import os
import sys
import tempfile

os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-lab-sample-")
os.environ.pop("AGORA_LAB_PROJECT", None)

from agora_sidecar import lab  # noqa: E402


class Charter:
    """Just enough of a charter for the desk: the Lab lead is on it."""

    def get(self, contractor_id):
        return object() if contractor_id == lab.LAB else None


desk = lab.LabDesk(Charter(), fake=True)
snapshot = desk.snapshot()
if "--running" in sys.argv:
    snapshot["run"] = {"id": "run_sample", "title": "Sample: add the weekly timeline to the export", "status": "running",
                       "lead_detail": "Editing scripts/sample_screens.py"}
print(json.dumps(snapshot))
