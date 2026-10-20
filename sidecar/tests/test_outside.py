"""Decisions outside the game (outside.py): the world's connection can't approve what is high-stakes; the one-time code
of a confirmation outside the game can, once, before it expires."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import http.client
import json
import os
import shutil
import stat
import sys
import tempfile
import unittest
import unittest.mock
from pathlib import Path

os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")

from websockets.asyncio.client import connect
from websockets.asyncio.server import serve

from agora_sidecar import confirm_key, outside
from agora_sidecar.charter import Charter
from agora_sidecar.server import Sidecar


def fresh_home() -> None:
    os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")


COACH = {"name": "Coach", "role": "Fitness planning", "description": "Plans workouts.",
         "persona": "You are encouraging.", "capabilities": ["memory.notebook"], "reason": "Asked for."}


class ConfirmationTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.now = 1000.0
        self.channel = outside.Recorder()
        self.confirm = outside.Confirmations(self.channel, clock=lambda: self.now, on=True)
        self.acted: list[str] = []

    async def act(self, via: str) -> str:
        self.acted.append(via)
        return "Approved."

    async def test_a_code_works_once(self):
        await self.confirm.offer("approval:apr_1", "Approve?", [], "Approve", self.act)
        code = self.channel.codes["approval:apr_1"]
        self.assertEqual(await self.confirm.redeem(code, "desktop"), (True, "Approved."))
        ok, words = await self.confirm.redeem(code, "browser")
        self.assertFalse(ok)
        self.assertIn("already used", words)
        self.assertEqual(self.acted, ["desktop"])

    async def test_a_code_expires(self):
        await self.confirm.offer("approval:apr_1", "Approve?", [], "Approve", self.act)
        code = self.channel.codes["approval:apr_1"]
        self.assertIsNotNone(self.confirm.waiting("approval:apr_1"))
        self.now += outside.CONFIRM_SECONDS + 1
        self.assertIsNone(self.confirm.waiting("approval:apr_1"))
        self.assertFalse((await self.confirm.redeem(code, "desktop"))[0])
        self.assertEqual(self.acted, [])

    async def test_a_second_press_opens_it_again_and_keeps_the_first_code(self):
        # A second press on the same request used to cancel the page the first one opened, so nothing seemed to happen.
        await self.confirm.offer("approval:apr_1", "Approve?", [], "Approve", self.act)
        first = self.channel.codes["approval:apr_1"]
        await self.confirm.offer("approval:apr_1", "Approve?", [], "Approve", self.act)
        second = self.channel.codes["approval:apr_1"]
        self.assertNotEqual(first, second)
        for code in ("x" * 32, "", "../../etc"):
            self.assertFalse((await self.confirm.redeem(code, "browser"))[0])
        self.assertTrue((await self.confirm.redeem(first, "browser"))[0], "the first page still works")
        self.assertFalse((await self.confirm.redeem(second, "browser"))[0], "once decided, every code is spent")
        self.assertEqual(self.acted, ["browser"])

    async def test_a_different_decision_under_the_key_retires_the_old_code(self):
        await self.confirm.offer("repo:publish", "Publish?", ["Push commit aaaa."], "Publish", self.act)
        old = self.channel.codes["repo:publish"]
        await self.confirm.offer("repo:publish", "Publish?", ["Push commit bbbb."], "Publish", self.act)
        self.assertFalse((await self.confirm.redeem(old, "browser"))[0])
        self.assertTrue((await self.confirm.redeem(self.channel.codes["repo:publish"], "browser"))[0])

    async def test_the_desktop_notification_answers_the_server_and_carries_no_code(self):
        spawned: list[tuple] = []

        class Child:
            def __init__(self, out: bytes):
                self.returncode = None
                self.stdout = self
                self.out = out

            async def read(self):
                self.returncode = 0
                return self.out

            async def wait(self):
                self.returncode = 0
                return 0

        async def spawn(*argv, **kwargs):
            spawned.append((argv, kwargs.get("env", {})))
            return Child(b"confirm\n" if len(spawned) == 1 else b"")

        os.environ["ANTHROPIC_API_KEY"] = "sk-not-for-children"
        try:
            desktop = outside.Desktop(lambda code: f"http://127.0.0.1:1/confirm/{code}",
                                      which=lambda name: f"/usr/bin/{name}" if name == "notify-send" else None,
                                      spawn=spawn)
            confirm = outside.Confirmations(desktop, on=True)
            how = await confirm.offer("approval:apr_1", "Approve: create Coach", ["Genesis asks."], "Approve", self.act)
            self.assertIn("notification on your desktop", how)
            self.assertIn("“Approve”", how)
            for _ in range(50):
                if len(spawned) >= 2:
                    break
                await asyncio.sleep(0.01)
        finally:
            os.environ.pop("ANTHROPIC_API_KEY")
        self.assertEqual(self.acted, ["desktop"])
        argv, env = spawned[0]
        self.assertEqual(argv[0], "notify-send")
        self.assertIn("--action=confirm=Approve", argv)
        self.assertIn("--action=default=Open in your browser", argv)  # a click on a card without buttons
        self.assertNotIn("ANTHROPIC_API_KEY", env)
        self.assertIn("Done: Approved.", spawned[1][0])  # what it did, told on the desktop
        self.assertIsNone(confirm.waiting("approval:apr_1"), "used")

    async def test_a_click_on_a_card_without_buttons_opens_the_page_and_decides_nothing(self):
        spawned: list[tuple] = []

        class Child:
            returncode = None

            def __init__(self, out: bytes):
                self.stdout, self.out = self, out

            async def read(self):
                self.returncode = 0
                return self.out

            async def wait(self):
                self.returncode = 0
                return 0

        async def spawn(*argv, **kwargs):
            spawned.append(argv)
            return Child(b"default\n" if len(spawned) == 1 else b"")

        desktop = outside.Desktop(lambda code: f"http://127.0.0.1:1/confirm/{code}",
                                  which=lambda name: f"/usr/bin/{name}", spawn=spawn)
        confirm = outside.Confirmations(desktop, on=True)
        await confirm.offer("phone:pair", "Pair a phone?", [], "Show the code", self.act)
        for _ in range(50):
            if len(spawned) >= 2:
                break
            await asyncio.sleep(0.01)
        self.assertEqual(spawned[1][0], "/usr/bin/xdg-open")
        self.assertTrue(spawned[1][1].startswith("http://127.0.0.1:1/confirm/"))
        self.assertEqual(self.acted, [], "opening the page decides nothing")
        self.assertIsNotNone(confirm.waiting("phone:pair"))


def runtime_folder() -> Path:
    """A stand-in for $XDG_RUNTIME_DIR: this user's, 0700 (mkdtemp makes it so)."""
    return Path(tempfile.mkdtemp(prefix="agora-run-"))


GODOT_PEER = """extends SceneTree
# What merged game code could do: a Unix socket from a class name built from parts (DENIED_CODE refuses the name).
func _init() -> void:
	var peer = JSON.to_native({"type": "StreamPeer" + "UDS", "props": []}, true)
	var answer := ""
	if peer.connect_to_host(OS.get_cmdline_user_args()[0]) == OK:
		var start := Time.get_ticks_msec()
		while peer.get_status() == StreamPeerSocket.STATUS_CONNECTING and Time.get_ticks_msec() - start < 5000:
			peer.poll()
			OS.delay_msec(10)
		peer.put_data("confirm\n".to_utf8_buffer())
		while Time.get_ticks_msec() - start < 10000 and not answer.ends_with("\n"):
			peer.poll()
			var count: int = peer.get_available_bytes()
			if count > 0:
				answer += peer.get_utf8_string(count)
			elif peer.get_status() != StreamPeerSocket.STATUS_CONNECTED:
				break
			OS.delay_msec(10)
	print("ANSWER " + answer.strip_edges())
	quit()
"""


class ShortcutTests(unittest.IsolatedAsyncioTestCase):
    """The confirm key (DECISIONS 272): Super+Y confirms the one confirmation waiting, once, for the owner's own key
    only, and says what it decided on the desktop."""

    async def asyncSetUp(self):
        self.now, self.wall = [1000.0], [1_800_000_000.0]
        self.channel = outside.Recorder()
        self.confirm = outside.Confirmations(self.channel, clock=lambda: self.now[0], on=True)
        self.runtime = runtime_folder()
        self.path = self.runtime / "agent-agora" / "confirm-1.sock"
        self.told: list[str] = []
        self.acted: list[str] = []
        self.key = await self.started()

    async def started(self, **options) -> outside.Shortcut:
        async def tell(words):
            self.told.append(words)
        options = {"port": 1, "path": self.path, "godot": set(), "record": self.runtime / "shortcut.json",
                   "wall": lambda: self.wall[0], **options}
        key = outside.Shortcut(self.confirm, tell, **options)
        self.assertTrue(await key.start())
        self.addAsyncCleanup(key.stop)
        return key

    async def act(self, via: str) -> str:
        self.acted.append(via)
        return "Approved: Merge the Lab's change"

    async def press(self) -> tuple:
        return await asyncio.to_thread(confirm_key.ask, str(self.path), 10.0)

    async def offer(self, key="approval:apr_1", title="Approve: Merge the Lab's change", age=2.0):
        how = await self.confirm.offer(key, title, ["The Analyst asks."], "Approve", self.act)
        self.now[0] += age
        return how

    async def test_the_key_confirms_the_one_waiting_once(self):
        self.assertEqual(stat.S_IMODE(os.lstat(self.path.parent).st_mode), 0o700)
        self.assertEqual(stat.S_IMODE(os.lstat(self.path).st_mode), 0o600)
        await self.offer()
        # The file the owner's key runs, as the binding runs it: python -I, nothing from the package around it.
        client = await asyncio.create_subprocess_exec(
            sys.executable, "-I", confirm_key.__file__, cwd=self.runtime, stdout=asyncio.subprocess.PIPE,
            env={"PATH": os.environ.get("PATH", ""), "XDG_RUNTIME_DIR": str(self.runtime), "AGORA_PORT": "1"})
        out, _ = await asyncio.wait_for(client.communicate(), 30)
        self.assertEqual((client.returncode, out.decode().strip()), (0, "Done: Approved: Merge the Lab's change"))
        self.assertEqual(self.acted, ["shortcut"], "redeemed as \"you (shortcut)\"'s channel")
        self.assertEqual(self.told, ["Done: Approved: Merge the Lab's change"], "told on the desktop, naming it")
        self.assertFalse((await self.confirm.redeem(self.channel.codes["approval:apr_1"], "browser"))[0], "used")
        self.assertEqual(await self.press(), (False, "Nothing is waiting."))
        self.assertEqual(self.acted, ["shortcut"])

    async def test_several_or_none_waiting_confirm_nothing(self):
        self.assertEqual(await self.press(), (False, "Nothing is waiting."))
        await self.offer("approval:apr_1", "Approve: Merge the Lab's change")
        await self.offer("phone:pair", "Pair a phone with your Hyprtown?")
        ok, words = await self.press()
        self.assertFalse(ok)
        self.assertEqual(words, "Not done: 2 waiting (“Approve: Merge the Lab's change”; “Pair a phone with your "
                                "Hyprtown?”): open the page or the phone.")
        self.assertEqual((self.acted, self.told[-1]), ([], words))

    async def test_only_once_shown_and_a_second_old(self):
        await self.offer(age=0.2)
        ok, words = await self.press()
        self.assertFalse(ok)
        self.assertIn("only just appeared. Press Super+Y again", words)
        self.now[0] += 1.0
        self.assertTrue((await self.press())[0])
        self.confirm.channel = None  # nothing outside the game showed it: the key can't stand in for reading it
        await self.offer("approval:apr_2")
        ok, words = await self.press()
        self.assertFalse(ok)
        self.assertIn("was never shown on your desktop", words)
        self.assertEqual(self.acted, ["shortcut"])

    async def test_the_first_press_says_it_is_set_up_and_the_words_name_the_key(self):
        self.assertFalse(self.key.ready())
        desktop = outside.Desktop(lambda code: f"http://127.0.0.1:1/confirm/{code}", which=lambda name: None)
        self.confirm.channel = desktop
        self.assertNotIn("Super+Y", await self.confirm.offer("approval:apr_1", "Approve: X", [], "Approve", self.act))
        self.confirm.drop("approval:apr_1")
        await self.press()  # the hello: "Nothing is waiting", and set up from now
        self.assertTrue(self.key.ready())
        self.assertTrue(json.loads((self.runtime / "shortcut.json").read_text())["pressed_at"])
        spawned = []

        class Child:
            returncode = None

            async def read(self):
                await asyncio.sleep(3600)

            def terminate(self):
                self.returncode = -15

        async def spawn(*argv, **kwargs):
            spawned.append(argv)
            child = Child()
            child.stdout = child
            return child
        desktop.which, desktop.spawn = (lambda name: f"/usr/bin/{name}"), spawn
        how = await self.confirm.offer("approval:apr_2", "Approve: Y", ["The Mason asks."], "Approve", self.act)
        self.assertTrue(how.startswith("press Super+Y to confirm (the notification on your desktop names what it "
                                       "confirms)"), how)
        self.assertEqual(spawned[0][-1], "Press Super+Y to confirm.\nThe Mason asks.")
        self.confirm.drop("approval:apr_2")
        # A month without a press: it might no longer be bound, so the words stop naming it.
        self.wall[0] += outside.KEY_FRESH + 1
        self.assertFalse(self.key.ready())

    async def test_another_user_or_godot_is_refused(self):
        await self.offer()
        for options in ({"uid": os.getuid() + 1}, {"godot": {os.path.realpath(sys.executable)}}):
            await self.key.stop()
            self.key = await self.started(**options)
            ok, words = await self.press()
            self.assertFalse(ok)
            self.assertIn("nothing was decided", words)
        self.assertIn("the game itself", words)
        self.assertEqual(self.told, [words], "a press from the game is said on the desktop; another user's isn't")
        self.assertEqual(self.acted, [])
        self.assertIsNotNone(self.confirm.waiting("approval:apr_1"), "still waiting for the owner")

    def test_a_program_the_game_started_is_refused_too(self):
        proc = runtime_folder()

        def process(pid, parent, exe):
            (proc / str(pid)).mkdir()
            (proc / str(pid) / "stat").write_text(f"{pid} (a (tricky) name) S {parent} 1 1 0\n")
            if exe:
                (proc / str(pid) / "exe").symlink_to(exe)
        process(100, 1, "/usr/bin/Hyprland")
        process(200, 100, "/home/me/.local/share/mise/installs/godot/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64")
        process(300, 200, "/usr/bin/python3.14")
        process(400, 100, "/usr/bin/python3.14")
        process(500, 100, "")
        process(600, 100, "/opt/engine/run-it")
        refusal = outside.peer_refusal
        me = os.getuid()
        self.assertEqual(refusal(200, me, own_uid=me, godot=set(), proc=proc), "the game itself")
        self.assertEqual(refusal(300, me, own_uid=me, godot=set(), proc=proc), "a program the game started")
        self.assertEqual(refusal(400, me, own_uid=me, godot=set(), proc=proc), "", "the key, run by the desktop")
        self.assertEqual(refusal(400, me + 1, own_uid=me, godot=set(), proc=proc), "another user")
        self.assertIn("can't identify", refusal(500, me, own_uid=me, godot=set(), proc=proc))
        self.assertEqual(refusal(600, me, own_uid=me, godot={"/opt/engine/run-it"}, proc=proc), "the game itself",
                         "AGORA_GODOT under another name")

    @unittest.skipUnless(shutil.which("godot"), "needs Godot")
    async def test_a_real_godot_process_is_refused(self):
        await self.offer()
        await self.key.stop()
        self.key = await self.started(godot=None)  # the real list: AGORA_GODOT, godot on the PATH, the file's name
        scratch = runtime_folder()
        (scratch / "peer.gd").write_text(GODOT_PEER)
        env = {**os.environ, "XDG_DATA_HOME": str(scratch / "data"), "XDG_CONFIG_HOME": str(scratch / "config"),
               "XDG_CACHE_HOME": str(scratch / "cache"), "AGORA_PORT": "1"}
        child = await asyncio.create_subprocess_exec(
            shutil.which("godot"), "--headless", "--script", str(scratch / "peer.gd"), "--", str(self.path),
            cwd=scratch, env=env, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.STDOUT)
        out, _ = await asyncio.wait_for(child.communicate(), 60)
        self.assertIn("ANSWER", out.decode(), "Godot ran the script (it may not read the answer before it closes)")
        for _ in range(100):
            if self.told:
                break
            await asyncio.sleep(0.02)
        self.assertEqual(self.told, ["Not done: a press came from the game itself, not your key, so nothing was "
                                     "decided."])
        self.assertEqual(self.acted, [])
        self.assertIsNotNone(self.confirm.waiting("approval:apr_1"))

    def test_the_client_without_a_server(self):
        self.assertEqual(confirm_key.socket_path(8765, {}), "", "no runtime folder (macOS): nothing to reach")
        self.assertEqual(confirm_key.socket_path(None, {"XDG_RUNTIME_DIR": "/run/user/1000", "AGORA_PORT": "9001"}),
                         "/run/user/1000/agent-agora/confirm-9001.sock")
        ok, words = confirm_key.ask(str(self.runtime / "agent-agora" / "confirm-2.sock"))
        self.assertIsNone(ok)
        self.assertIn("isn't running", words)

    def test_result_words(self):
        self.assertEqual(outside.result_words(True, "Approved: X"), "Done: Approved: X")
        self.assertEqual(outside.result_words(True, "That was already decided."), "Not done: That was already decided.")
        self.assertEqual(outside.result_words(True, "Not done: GitHub moved."), "Not done: GitHub moved.")
        self.assertEqual(outside.result_words(False, "It expired."), "Not done: It expired.")


class StakesTests(unittest.TestCase):
    def setUp(self):
        fresh_home()
        self.charter = Charter()

    def test_every_waiting_card_is_in_the_list_the_world_gets(self):
        # A busy day of auto-decided cards used to push a waiting one past the newest 20 (DECISIONS 220).
        items = [{"id": "apr_old", "status": "pending"}] + [{"id": f"apr_{n}", "status": "approved"} for n in range(30)]
        self.charter.approvals = lambda: items
        snapshot = self.charter.approvals_snapshot()
        self.assertEqual(snapshot["pending"], 1)
        self.assertEqual(len(snapshot["items"]), 21)
        self.assertEqual((snapshot["items"][0]["id"], snapshot["items"][-1]["id"]), ("apr_29", "apr_old"))

    def test_what_is_decided_outside(self):
        def stakes(kind, payload=None):
            return outside.approval_stakes(self.charter, {"kind": kind, "payload": payload or {}})
        for kind in ("contractor.create", "repo.publish", "repo.sync", "mail.unsubscribe", "mail.tidy"):
            self.assertIn("always asks", stakes(kind), kind)
        self.assertIn("test", stakes("task.merge", {"tests_changed": ["It no longer checks the pier."]}))
        self.assertIn("network", stakes("lab.merge", {"asks_because": "it reaches the network"}), "the Lab's")
        # Another desk's (DECISIONS 221): its card still asks, but its scripts never run in the game, so no second step;
        # a sensitive desk's, or one no longer listed, is still confirmed outside.
        desk = {"asks_because": "it reaches the network", "project": "maproom"}
        with unittest.mock.patch.object(outside.projects, "entry", return_value={"readable": {"sensitive": False}}):
            self.assertEqual(stakes("lab.merge", desk), "")
        with unittest.mock.patch.object(outside.projects, "entry", return_value={"readable": {"sensitive": True}}):
            self.assertIn("network", stakes("lab.merge", desk))
        self.assertIn("network", stakes("lab.merge", desk), "a desk that isn't listed")
        for kind in ("project.add", "project.new"):  # a new desk: an agent with its own permissions (DECISIONS 188)
            self.assertIn("an agent with its own permissions", stakes(kind), kind)
        for kind, payload in (("task.start", {}), ("task.merge", {}), ("lab.merge", {}), ("mail.archive", {}),
                              ("job.start", {"capability": "world.change"}), ("research.start", {})):
            self.assertEqual(stakes(kind, payload), "", kind)

    def test_only_giving_more_is_decided_outside(self):
        raises = outside.permission_raises
        self.assertTrue(raises([{"capability": "world.change", "old": "ask", "new": "tell"}]))
        self.assertTrue(raises([{"capability": "world.change", "old": "deny", "new": "watch"}]))
        self.assertTrue(raises([{"budget": "usd_per_day", "old": 5.0, "new": 6.0}]))
        self.assertTrue(raises([{"budget": "usd_per_day", "old": 5.0, "new": None}]))
        self.assertFalse(raises([{"capability": "world.change", "old": "tell", "new": "ask"},
                                 {"budget": "tasks_per_day", "old": 12, "new": 3},
                                 {"budget": "usd_per_day", "old": None, "new": 2.0}]))


class WorldConnectionTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        fresh_home()
        self.sidecar = Sidecar("secret", fake=True)
        self.assertTrue(self.sidecar.outside.on, "on by default")
        self.server = await serve(self.sidecar.handle, "127.0.0.1", 0, process_request=self.sidecar.http)
        self.port = self.server.sockets[0].getsockname()[1]
        self.sidecar.port = self.port
        self.url = f"ws://127.0.0.1:{self.port}"
        self.frames: list[str] = []

    async def asyncTearDown(self):
        self.server.close()
        await self.server.wait_closed()

    async def recv_until(self, ws, kind, state=None):
        while True:
            raw = await asyncio.wait_for(ws.recv(), timeout=2)
            self.frames.append(raw)
            message = json.loads(raw)
            if message.get("type") == kind and (state is None or message.get("state") == state):
                return message

    async def join(self, ws):
        await ws.send(json.dumps({"type": "auth", "token": "secret"}))
        await self.recv_until(ws, "reports")

    def get(self, path, host=None):
        def fetch():
            connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
            connection.request("GET", path, headers={"Host": host or f"127.0.0.1:{self.port}"})
            try:
                answer = connection.getresponse()
                return answer.status, answer.read().decode()
            finally:
                connection.close()
        return asyncio.to_thread(fetch)

    async def test_the_world_cannot_approve_a_new_helper_and_the_code_can_once(self):
        charter = self.sidecar.charter
        approval = charter.propose_contractor(charter.get("genesis"), dict(COACH))
        async with connect(self.url) as ws:
            await self.join(ws)
            # What a disguised line in merged game code would send: refused, nothing decided.
            await ws.send(json.dumps({"type": "re" + "solve", "approval_id": approval["id"], "decision": "approve"}))
            self.assertIn("Confirm this outside the game", (await self.recv_until(ws, "error"))["message"])
            shown = [json.loads(frame) for frame in self.frames]
            latest = [message for message in shown if message.get("type") == "approvals"][-1]  # sent with the offer
            item = next(a for a in latest["items"] if a["id"] == approval["id"])
            self.assertEqual(item["status"], "pending")
            self.assertIn("always asks", item["confirm_outside"])
            self.assertIn("notification on your desktop", item["outside"]["how"])
            # Genesis is told where it can be decided, and that a confirmation is open now (roster.where_words).
            told = self.sidecar.agent.roster.line()
            self.assertIn(f"{approval['id']}, contractor.create", told)
            self.assertIn("only opens a confirmation outside the game, because “", told)
            self.assertIn("one is open now, until", told)
            self.assertIsNone(charter.get("coach"))
            code = self.sidecar.outside.channel.codes[f"approval:{approval['id']}"]
            self.assertFalse(any(code in frame for frame in self.frames), "the code never reaches the world")
            # The page: another host is refused; showing it decides nothing; its button decides, once.
            self.assertEqual((await self.get(f"/confirm/{code}", host="agora.example:80"))[0], 403)
            status, body = await self.get(f"/confirm/{code}")
            self.assertEqual(status, 200)
            self.assertIn("Create Coach", body)
            self.assertIsNone(charter.get("coach"))
            status, body = await self.get(f"/confirm/{code}/yes")
            self.assertEqual(status, 200)
            self.assertIn("Approved", body)
            self.assertIsNotNone(charter.get("coach"))
            decided = next(a for a in charter.approvals() if a["id"] == approval["id"])
            self.assertEqual(decided["decided_by"], "you (browser)")
            self.assertEqual((await self.get(f"/confirm/{code}/yes"))[0], 404)

    async def test_the_key_confirms_what_the_world_only_asked_for_and_its_code_never_reaches_the_world(self):
        charter = self.sidecar.charter
        now = [100.0]
        self.sidecar.outside.clock = lambda: now[0]
        told = []

        async def tell(words):
            told.append(words)
        runtime = runtime_folder()
        path = runtime / "agent-agora" / "confirm-1.sock"
        key = outside.Shortcut(self.sidecar.outside, tell, port=1, path=path, godot=set(),
                               record=runtime / "shortcut.json")
        self.assertTrue(await key.start())
        self.addAsyncCleanup(key.stop)
        self.sidecar.shortcut = key
        key.pressed_at = key.wall()  # pressed once before: set up
        approval = charter.propose_contractor(charter.get("genesis"), dict(COACH))
        async with connect(self.url) as ws:
            await self.join(ws)
            # The world's connection still decides nothing: an approve only asks, and no message of its own confirms.
            await ws.send(json.dumps({"type": "re" + "solve", "approval_id": approval["id"], "decision": "approve"}))
            await self.recv_until(ws, "error")
            await ws.send(json.dumps({"type": "confirm"}))
            await ws.send(json.dumps({"type": "shortcut", "action": "confirm"}))
            await asyncio.sleep(0.1)
            self.assertIsNone(charter.get("coach"))
            item = next(a for a in [json.loads(f) for f in self.frames if '"approvals"' in f][-1]["items"]
                        if a["id"] == approval["id"])
            self.assertEqual(item["confirm_key"], "Super+Y", "the card can say Press Super+Y to confirm")
            self.assertIn("a desktop notification the owner confirms with Super+Y", self.sidecar.agent.roster.line(),
                          "Genesis can say so too")
            now[0] += 2
            ok, words = await asyncio.to_thread(confirm_key.ask, str(path), 10.0)
            self.assertTrue(ok, words)
            self.assertTrue(words.startswith("Done: Approved: Create Coach"), words)
            self.assertEqual(told, [words])
            self.assertIsNotNone(charter.get("coach"))
            decided = next(a for a in charter.approvals() if a["id"] == approval["id"])
            self.assertEqual(decided["decided_by"], "you (shortcut)")
            await self.recv_until(ws, "approvals")
        codes = list(self.sidecar.outside.channel.codes.values())
        self.assertTrue(codes)
        self.assertFalse(any(code in frame for frame in self.frames for code in codes),
                         "no code, the page's or the key's, ever reaches the world")
        self.assertEqual(key.codes, {}, "the key's code is spent with the decision")

    async def test_reject_and_routine_approvals_stay_in_the_game(self):
        charter = self.sidecar.charter
        approval = charter.propose_contractor(charter.get("genesis"), dict(COACH))
        async with connect(self.url) as ws:
            await self.join(ws)
            await ws.send(json.dumps({"type": "resolve", "approval_id": approval["id"], "decision": "reject"}))
            await self.recv_until(ws, "approvals")
        self.assertEqual(next(a for a in charter.approvals() if a["id"] == approval["id"])["status"], "rejected")

    async def test_raising_a_level_is_confirmed_outside_lowering_is_not(self):
        charter = self.sidecar.charter
        async with connect(self.url) as ws:
            await self.join(ws)
            raise_it = [{"contractor_id": "builder", "budget": {"tasks_per_day": 20}}]
            await ws.send(json.dumps({"type": "permissions", "action": "preview", "changes": raise_it}))
            token = (await self.recv_until(ws, "permissions", "preview"))["token"]
            await ws.send(json.dumps({"type": "permissions", "action": "confirm", "token": token}))
            self.assertIn("outside the game", (await self.recv_until(ws, "permissions", "outside"))["detail"])
            self.assertEqual(charter.get("builder").budget["tasks_per_day"], 12)
            code = self.sidecar.outside.channel.codes[f"permissions:{token}"]
            self.assertTrue((await self.sidecar.outside.redeem(code, "desktop"))[0])
            saved = await self.recv_until(ws, "permissions", "saved")
            self.assertEqual((saved["history"][0]["new"], saved["history"][0]["via"]), (20, "desktop"))
            lower = [{"contractor_id": "builder", "budget": {"tasks_per_day": 3}}]
            await ws.send(json.dumps({"type": "permissions", "action": "preview", "changes": lower}))
            token = (await self.recv_until(ws, "permissions", "preview"))["token"]
            await ws.send(json.dumps({"type": "permissions", "action": "confirm", "token": token}))
            await self.recv_until(ws, "permissions", "saved")
            self.assertEqual(charter.get("builder").budget["tasks_per_day"], 3)

    async def test_pairing_a_phone_shows_its_code_only_outside(self):
        relay = self.sidecar.relay
        async with connect(self.url) as ws:
            await self.join(ws)
            await ws.send(json.dumps({"type": "phone", "action": "pair"}))
            self.assertIn("Confirm this outside the game", (await self.recv_until(ws, "error"))["message"])
            self.assertIsNone(relay.pairing)
            ok, words = await self.sidecar.outside.redeem(self.sidecar.outside.channel.codes["phone:pair"], "desktop")
            self.assertTrue(ok)
            self.assertIsNotNone(relay.pairing)
            self.assertIn(f"/pair {relay.pairing['code']}", words)
            phone = await self.recv_until(ws, "phone")
            while "pairing" not in phone:
                phone = await self.recv_until(ws, "phone")
            self.assertEqual(phone["pairing"]["code"], "")
            self.assertFalse(any(relay.pairing["code"] in frame for frame in self.frames))


if __name__ == "__main__":
    unittest.main()
