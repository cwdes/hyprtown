"""The agent screens' pages (screens.py, DECISIONS 123): documents made from run records only, behind the server's key.

What the hall's screen shows must be the records and nothing else: the run's title and state, its sandboxed preview
pictures (only those its own record names, only plain JPEGs in its own folder) or "No preview yet", its change or "No
change yet", and "No run selected" with nothing to show; demo data says SAMPLE. No page carries a script, every page
forbids loading anything but its own pictures, and nothing is cached. Without the key, nothing."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")

from websockets.asyncio.client import connect
from websockets.asyncio.server import serve

from agora_sidecar.runs import Runs, apply
from agora_sidecar.screens import HEADERS, MAX_LINES, ScreenPages
from agora_sidecar.server import Sidecar
from agora_sidecar.store import agora_home

JPEG = b"\xff\xd8\xff\xe0" + b"\x00" * 64


def fresh_home(test: unittest.TestCase) -> None:
    os.environ["AGORA_HOME"] = home = tempfile.mkdtemp(prefix="agora-test-")
    test.addCleanup(shutil.rmtree, home, True)


async def nothing(_message: dict) -> None:
    pass


def run_from(events: list[dict]) -> dict:
    snapshot: dict = {}
    for seq, event in enumerate(events, 1):
        apply(snapshot, {"seq": seq, "at": f"2026-10-08T09:{seq:02d}:00+00:00", **event})
    return snapshot


DIFF = """diff --git a/scripts/nordic/lamps.gd b/scripts/nordic/lamps.gd
index 1111111..2222222 100644
--- a/scripts/nordic/lamps.gd
+++ b/scripts/nordic/lamps.gd
@@ -1,3 +1,4 @@
 const LAMPS := 2
-const WARM := false
+const WARM := true
+const GLOW := 0.4
"""

STARTED = {"type": "run.started", "id": "run_ab12", "contractor_id": "builder", "source": "task",
           "title": "Lamps on the <jetty>", "note": ""}
CHANGE = {"type": "artifact.created", "id": "run_ab12-a1", "helper_id": "", "kind": "diff", "title": "Change", "body": DIFF}
PICTURES = {"type": "artifact.created", "id": "run_ab12-a3", "helper_id": "", "kind": "pictures", "title": "Before and after",
            "body": json.dumps({"pairs": [{"view": "view:Jetty", "before": "review/before-1.jpg", "after": "review/after-1.jpg"}]})}
REVIEW = {"type": "run.review", "review": {"sha": "0123456789abcdef", "branch": "agora/run_ab12", "summary": "Warm lamps.",
                                           "stat": {"files": ["scripts/nordic/lamps.gd"], "added": 2, "removed": 1}}}
FINISHED = {"type": "run.finished", "status": "completed", "detail": "Waiting for your review."}


class PagesTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        fresh_home(self)
        self.runs = Runs(nothing)
        self.pages = ScreenPages(self.runs, live=True, name_of=lambda cid: {"builder": "Mason"}.get(cid, cid))
        self.key = self.pages.key

    def add(self, run: dict) -> dict:
        self.runs.snapshots[run["id"]] = run
        return run

    def get(self, path: str):
        return self.pages.answer("GET", path)

    def text(self, path: str) -> str:
        page = self.get(path)
        self.assertEqual(page.status, 200, path)
        return page.body.decode("utf-8")

    def test_without_the_key_there_is_nothing(self):
        self.assertIsNone(self.get("/"), "Not a page: the WebSocket handshake goes on.")
        self.assertIsNone(self.get("/other"))
        for path in ["/screen/", "/screen/none", "/screen/wrong-key-wrong-key-wrong/none", f"/screen/{self.key}x/none",
                     f"/screen/{self.key[:-1]}/none", f"/screen/{self.key}/", f"/screen/{self.key}/elsewhere"]:
            self.assertEqual(self.get(path).status, 404, path)
        self.assertEqual(self.pages.answer("POST", f"/screen/{self.key}/none").status, 404)
        self.assertEqual(self.get(f"/screen/{self.key}/none").status, 200)
        other = ScreenPages(self.runs, live=True, name_of=str)
        self.assertNotEqual(other.key, self.key, "A fresh key each time the server starts.")
        self.assertGreaterEqual(len(self.key), 24)

    def test_no_run_selected_is_calm(self):
        text = self.text(f"/screen/{self.key}/none")
        self.assertIn("No run selected", text)
        self.assertIn("The Mason has no runs yet", text)
        self.assertNotIn("SAMPLE", text, "Your own (empty) records are not a sample.")

    def test_a_run_is_its_records_and_nothing_else(self):
        self.add(run_from([STARTED, CHANGE, REVIEW, FINISHED]))
        text = self.text(f"/screen/{self.key}/run/run_ab12")
        self.assertIn("Lamps on the &lt;jetty&gt;", text, "Titles are escaped, never markup.")
        self.assertNotIn("<jetty>", text)
        self.assertIn("Mason", text)
        self.assertIn("Finished · Waiting for your review", text)
        self.assertIn("1 file changed", text)
        self.assertIn('<div class="file">scripts/nordic/lamps.gd</div>', text)
        self.assertIn('<div class="add">+const WARM := true</div>', text)
        self.assertIn('<div class="del">-const WARM := false</div>', text)
        self.assertIn('<div class="hunk">@@ -1,3 +1,4 @@</div>', text)
        self.assertNotIn("index 1111111", text, "Git's bookkeeping lines are left out.")
        self.assertIn("No preview yet", text, "No pictures were recorded: said so.")
        self.assertIn("This run made no preview pictures.", text)
        self.assertNotIn("SAMPLE", text)
        self.assertEqual(self.get(f"/screen/{self.key}/run/run_nope").status, 404, "A run that doesn't exist isn't drawn.")

    def test_a_run_under_way_says_what_it_lacks(self):
        self.add(run_from([STARTED, {"type": "helper.spawned", "helper_id": "h1", "role": "light", "label": "Light",
                                      "bench": 0}]))
        text = self.text(f"/screen/{self.key}/run/run_ab12")
        self.assertIn("In progress", text)
        self.assertIn("No change yet", text)
        self.assertIn("finished a change in this run yet", text)
        self.assertIn("No preview yet", text)
        self.assertIn("once a change is finished", text)
        for invented in ["working", "thinking", "Light"]:
            self.assertNotIn(invented, text, "The page shows the change and its pictures, not activity.")

    def test_pictures_only_from_the_record_and_the_run_folder(self):
        self.add(run_from([STARTED, CHANGE, PICTURES, REVIEW, FINISHED]))
        folder = agora_home() / "runs" / "run_ab12" / "review"
        folder.mkdir(parents=True)
        (folder / "after-1.jpg").write_bytes(JPEG)
        (folder / "before-1.jpg").write_bytes(JPEG)
        (folder / "unlisted.jpg").write_bytes(JPEG)
        text = self.text(f"/screen/{self.key}/run/run_ab12")
        self.assertIn('src="run_ab12/picture/review/after-1.jpg"', text)
        self.assertIn('src="run_ab12/picture/review/before-1.jpg"', text)
        self.assertIn("Jetty viewpoint", text)
        self.assertNotIn("No preview yet", text)
        picture = self.get(f"/screen/{self.key}/run/run_ab12/picture/review/after-1.jpg")
        self.assertEqual((picture.status, picture.content_type, picture.body), (200, "image/jpeg", JPEG))
        refused = ["review/unlisted.jpg", "review/../../../sidecar.token", "review/%2e%2e/x.jpg", "looks/after-1.jpg",
                   "review/after-1.png", "review/after-1.jpg/x"]
        for relative in refused:
            self.assertEqual(self.get(f"/screen/{self.key}/run/run_ab12/picture/{relative}").status, 404, relative)
        # Not a JPEG, a link, or too big: not served even when the record names it.
        (folder / "after-1.jpg").write_bytes(b"<html>")
        self.assertEqual(self.get(f"/screen/{self.key}/run/run_ab12/picture/review/after-1.jpg").status, 404)
        (folder / "after-1.jpg").unlink()
        secret = Path(tempfile.mkdtemp()) / "secret.jpg"
        secret.write_bytes(JPEG)
        os.symlink(secret, folder / "after-1.jpg")
        self.assertEqual(self.get(f"/screen/{self.key}/run/run_ab12/picture/review/after-1.jpg").status, 404)
        os.unlink(folder / "after-1.jpg")
        (folder / "after-1.jpg").write_bytes(JPEG + b"\x00" * 4_000_001)
        self.assertEqual(self.get(f"/screen/{self.key}/run/run_ab12/picture/review/after-1.jpg").status, 404)
        # A review folder that is itself a link elsewhere.
        shutil.rmtree(folder)
        elsewhere = Path(tempfile.mkdtemp())
        (elsewhere / "after-1.jpg").write_bytes(JPEG)
        os.symlink(elsewhere, folder)
        self.assertEqual(self.get(f"/screen/{self.key}/run/run_ab12/picture/review/after-1.jpg").status, 404)

    def test_samples_say_so(self):
        self.add(run_from([{**STARTED, "source": "sample", "title": "Sample: add a fountain"}, CHANGE]))
        text = self.text(f"/screen/{self.key}/run/run_ab12")
        self.assertIn("SAMPLE · SCRIPTED SAMPLE RUN", text)
        self.assertIn("<title>SAMPLE · ", text)
        self.assertIn("no agent did this work", text)
        offline = ScreenPages(self.runs, live=False, name_of=str)
        for path in ["none", "run/run_ab12"]:
            body = offline.answer("GET", f"/screen/{offline.key}/{path}").body.decode()
            self.assertIn("SAMPLE · OFFLINE TEST SERVER", body, "Everything the offline test server holds is a sample.")

    def test_no_page_carries_a_script_and_none_is_kept(self):
        self.add(run_from([{**STARTED, "title": "<script>alert(1)</script>"},
                           {**CHANGE, "body": "+<script>alert(2)</script>\n+<img src=x onerror=alert(3)>"}]))
        for path in ["none", "run/run_ab12", "elsewhere"]:
            body = self.get(f"/screen/{self.key}/{path}").body.decode().lower()
            self.assertNotIn("<script", body)
            self.assertNotIn("<img src=x", body)
        self.assertIn("img-src 'self'", HEADERS["Content-Security-Policy"])
        self.assertIn("default-src 'none'", HEADERS["Content-Security-Policy"])
        self.assertNotIn("script-src", HEADERS["Content-Security-Policy"], "default-src 'none' forbids every script.")
        self.assertEqual(HEADERS["Cache-Control"], "no-store")

    def test_a_long_change_is_cut_and_says_where_the_rest_is(self):
        body = "\n".join(f"+line {n}" for n in range(MAX_LINES + 25))
        self.add(run_from([STARTED, {**CHANGE, "body": body}]))
        text = self.text(f"/screen/{self.key}/run/run_ab12")
        self.assertIn("25 more lines", text)
        self.assertIn(f"+line {MAX_LINES - 1}<", text)
        self.assertNotIn(f"+line {MAX_LINES}<", text)


class ServedTests(unittest.IsolatedAsyncioTestCase):
    """The pages over HTTP on the server's own port, beside the world's WebSocket, and their address in `ready`."""

    async def asyncSetUp(self):
        # A home of its own, left for the run's folder to remove (support.py): the server's heartbeat writes into it
        # until its loop has closed.
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        os.environ["AGORA_CHECKS"] = "fake"
        self.addCleanup(os.environ.pop, "AGORA_CHECKS", None)
        repo = Path(tempfile.mkdtemp(prefix="repo-"))
        subprocess.run(["git", "init", "-q", "-b", "main", str(repo)], check=True)
        os.environ["AGORA_REPO"] = str(repo)
        self.addCleanup(os.environ.pop, "AGORA_REPO", None)
        self.sidecar = Sidecar("secret", fake=True)
        self.server = await serve(self.sidecar.handle, "127.0.0.1", 0, process_request=self.sidecar.http)
        self.port = self.server.sockets[0].getsockname()[1]

    async def asyncTearDown(self):
        self.server.close()
        await self.server.wait_closed()

    async def fetch(self, path: str) -> tuple[int, dict, bytes]:
        reader, writer = await asyncio.open_connection("127.0.0.1", self.port)
        writer.write(f"GET {path} HTTP/1.1\r\nHost: 127.0.0.1:{self.port}\r\nConnection: close\r\n\r\n".encode())
        await writer.drain()
        raw = await asyncio.wait_for(reader.read(), 5)
        writer.close()
        head, _, body = raw.partition(b"\r\n\r\n")
        lines = head.decode().split("\r\n")
        headers = {name.lower(): value.strip() for name, _, value in (line.partition(":") for line in lines[1:])}
        return int(lines[0].split()[1]), headers, body

    async def test_the_world_is_told_where_and_the_pages_answer(self):
        async with connect(f"ws://127.0.0.1:{self.port}") as ws:
            await ws.send(json.dumps({"type": "auth", "token": "secret"}))
            ready = json.loads(await asyncio.wait_for(ws.recv(), 2))
        self.assertEqual(ready["type"], "ready")
        base = ready["screens"]
        self.assertEqual(base, f"http://127.0.0.1:{self.port}/screen/{self.sidecar.pages.key}/")
        path = base.split(str(self.port), 1)[1]
        status, headers, body = await self.fetch(path + "none")
        self.assertEqual(status, 200)
        self.assertEqual(headers["content-type"], "text/html; charset=utf-8")
        self.assertIn("default-src 'none'", headers["content-security-policy"])
        self.assertEqual(headers["cache-control"], "no-store")
        self.assertIn(b"No run selected", body)
        self.assertIn(b"SAMPLE", body, "The offline test server's pages are samples.")
        status, _, _ = await self.fetch("/screen/not-the-key-not-the-key/none")
        self.assertEqual(status, 404)
        # The world's own connection still works on the same port.
        async with connect(f"ws://127.0.0.1:{self.port}") as ws:
            await ws.send(json.dumps({"type": "auth", "token": "secret"}))
            self.assertEqual(json.loads(await asyncio.wait_for(ws.recv(), 2))["type"], "ready")

    async def test_a_sample_run_is_drawn_as_it_goes(self):
        run = await self.sidecar.runs.begin("builder", "sample", "Sample: add a fountain to the court", "SAMPLE")
        path = f"/screen/{self.sidecar.pages.key}/run/{run['id']}"
        status, _, body = await self.fetch(path)
        self.assertEqual(status, 200)
        self.assertIn(b"Sample: add a fountain to the court", body)
        self.assertIn(b"No change yet", body)
        await self.sidecar.runs.emit(run, {"type": "artifact.created", "id": f"{run['id']}-h2", "helper_id": "h2",
                                           "kind": "diff", "title": "Proposed change", "body": "+ fountain"})
        _, _, body = await self.fetch(path)
        self.assertIn(b"Proposed change", body)
        self.assertIn(b"+ fountain", body)


if __name__ == "__main__":
    unittest.main()
