"""The server running itself: the API key from a (mocked) Keychain that never reaches a log or a child process, the
"no key" state, restarting only once nothing runs, and the login item's plist and launchctl lines (macOS) and unit
and systemctl lines (Linux). Nothing here reads the real Keychain or talks to the real launchd or systemd: the lookup,
launchctl and systemctl are stand-ins."""
import asyncio
import io
import json
import logging
import os
import plistlib
import shutil
import socket
import stat
import subprocess
import sys
import tempfile
import unittest
from unittest import mock
from pathlib import Path

# Everything these tests make on disk is under one folder, removed when they are done (tearDownModule).
ROOT = Path(tempfile.mkdtemp(prefix="agora-selfstart-"))
os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="home-", dir=ROOT)
os.environ["AGORA_LAUNCH_AGENTS"] = tempfile.mkdtemp(prefix="agents-", dir=ROOT)
os.environ["AGORA_LAUNCHCTL"] = "/nonexistent/launchctl"  # anything that slips past the stand-ins fails, not launchd
os.environ["AGORA_SYSTEMD_USER"] = tempfile.mkdtemp(prefix="units-", dir=ROOT)
os.environ["AGORA_SYSTEMCTL"] = "/nonexistent/systemctl"  # nor the user's real systemd

from websockets.asyncio.client import connect
from websockets.asyncio.server import serve
from websockets.exceptions import ConnectionClosed

from agora_sidecar import credentials, lifecycle, loginitem, sandbox, workspace
from agora_sidecar.server import NoKeyAgent, Sidecar

KEY = "sk-ant-api03-" + "Zq7" * 30 + "-testOnlyAA"  # shaped like a key; not one


_home_before = {}


def setUpModule():
    _home_before["AGORA_HOME"] = os.environ.get("AGORA_HOME")


def tearDownModule():
    # The tests that run next find the Agora home they had, not one removed here.
    if _home_before.get("AGORA_HOME"):
        os.environ["AGORA_HOME"] = _home_before["AGORA_HOME"]
    shutil.rmtree(ROOT, ignore_errors=True)


def scratch(prefix: str) -> Path:
    return Path(tempfile.mkdtemp(prefix=prefix, dir=ROOT))


def fresh_home() -> Path:
    home = scratch("home-")
    os.environ["AGORA_HOME"] = str(home)
    return home


def found(key=KEY):
    return lambda: credentials.Lookup(key=key)


def never():
    raise AssertionError("the Keychain must not be asked")


def env_of_child() -> str:
    """What a process the server starts the ordinary way would see."""
    return subprocess.run(["/usr/bin/env"], capture_output=True, text=True, check=True).stdout


class KeychainLookupTests(unittest.TestCase):
    def test_asks_security_directly_with_a_time_limit(self):
        calls = []

        def run(argv, **options):
            calls.append((argv, options))
            return subprocess.CompletedProcess(argv, 0, stdout=KEY + "\n", stderr="")

        result = credentials.keychain_lookup(run=run, platform="darwin")
        self.assertEqual(result.key, KEY)
        [(argv, options)] = calls
        self.assertEqual(argv, ["/usr/bin/security", "find-generic-password", "-s", "anthropic-api-key", "-w"])
        self.assertFalse(options.get("shell", False))
        self.assertGreater(options["timeout"], 0)
        self.assertNotIn(KEY, repr(result), "The key is not in the lookup's repr.")

    def test_problems_are_said_without_the_secret(self):
        def answer(code, out="", err=""):
            return lambda argv, **_: subprocess.CompletedProcess(argv, code, stdout=out, stderr=err)

        mac = "darwin"
        missing = credentials.keychain_lookup(run=answer(44, err="security: SecKeychainSearchCopyNext: The specified "
                                                                 "item could not be found in the keychain.\n"),
                                              platform=mac)
        self.assertIsNone(missing.key)
        self.assertIn("no Keychain item named anthropic-api-key", missing.problem)
        refused = credentials.keychain_lookup(run=answer(51, out=KEY, err="security: User canceled the operation.\n"),
                                              platform=mac)
        self.assertIsNone(refused.key)
        self.assertIn("User canceled", refused.problem)
        self.assertNotIn(KEY, refused.problem)
        self.assertIn("empty", credentials.keychain_lookup(run=answer(0, out="\n"), platform=mac).problem)

        def slow(argv, **options):
            raise subprocess.TimeoutExpired(argv, options["timeout"])

        self.assertIn("didn't answer", credentials.keychain_lookup(run=slow, platform=mac).problem)

    def test_on_linux_it_asks_the_keyring(self):
        calls = []

        def run(argv, **options):
            calls.append((argv, options))
            return subprocess.CompletedProcess(argv, 0, stdout=KEY, stderr="")

        session = {"DBUS_SESSION_BUS_ADDRESS": "unix:path=/run/user/1000/bus", "XDG_RUNTIME_DIR": "/run/user/1000"}
        with mock.patch.dict(os.environ, session):
            self.assertEqual(credentials.keychain_lookup(run=run, platform="linux").key, KEY)
        [(argv, options)] = calls
        self.assertEqual(argv, ["/usr/bin/secret-tool", "lookup", "service", "anthropic-api-key"])
        self.assertFalse(options.get("shell", False))
        self.assertNotIn(credentials.ENV, options["env"], "The keyring's tool is given no key.")
        self.assertEqual(options["env"]["DBUS_SESSION_BUS_ADDRESS"], session["DBUS_SESSION_BUS_ADDRESS"])

        def answer(code, out="", err=""):
            return lambda argv, **_: subprocess.CompletedProcess(argv, code, stdout=out, stderr=err)

        missing = credentials.keychain_lookup(run=answer(1), platform="linux")
        self.assertIn("no keyring item named anthropic-api-key", missing.problem)
        locked = credentials.keychain_lookup(run=answer(1, err="secret-tool: Cannot autolaunch D-Bus without X11\n"),
                                             platform="linux")
        self.assertIsNone(locked.key)
        self.assertIn("Cannot autolaunch D-Bus", locked.problem)
        self.assertEqual(credentials.add_command("linux"),
                         "secret-tool store --label='Anthropic API key' service anthropic-api-key")
        self.assertEqual(credentials.add_command("darwin"),
                         'security add-generic-password -U -a "$USER" -s anthropic-api-key -w')


class KeyStaysInTheServerTests(unittest.TestCase):
    def setUp(self):
        fresh_home()
        credentials.reset()
        self.addCleanup(credentials.reset)
        self.addCleanup(os.environ.pop, credentials.ENV, None)

    def assert_children_never_see_it(self):
        self.assertNotIn(credentials.ENV, os.environ)
        self.assertNotIn(KEY, env_of_child())
        self.assertNotIn(KEY, json.dumps(workspace._env()))
        if sandbox.isolates():  # sandbox-exec on macOS, bubblewrap on Linux
            out = scratch("env-")
            result = asyncio.run(sandbox.run(["/usr/bin/env"], cwd=out, out=out, name="env", writable=[out],
                                             readable=[], timeout=20))
            self.assertIn("HOME=", result.output, "The sandboxed child ran.")
            self.assertNotIn(KEY, result.output)

    def test_a_key_from_the_environment_leaves_it(self):
        os.environ[credentials.ENV] = KEY
        state = credentials.load(fake=False, lookup=never)
        self.assertEqual((state.state, state.source), ("ok", "environment"))
        self.assertEqual(credentials.api_key(), KEY)
        self.assertNotIn(KEY, repr(state) + json.dumps(state.public()))
        self.assert_children_never_see_it()

    def test_a_key_from_the_keychain_never_enters_it(self):
        state = credentials.load(fake=False, environ=dict(os.environ), lookup=found())
        self.assertEqual((state.state, state.source), ("ok", "keychain"))
        self.assertEqual(credentials.api_key(), KEY)
        self.assert_children_never_see_it()

    def test_the_offline_model_never_asks_the_keychain(self):
        os.environ[credentials.ENV] = KEY
        self.assertEqual(credentials.load(fake=True, lookup=never).state, "not_needed")
        self.assertIsNone(credentials.api_key())
        self.assert_children_never_see_it()

    def test_a_key_that_could_be_echoed_is_refused(self):
        state = credentials.load(fake=False, environ={}, lookup=found("sk-ant-api03-has a space-AA"))
        self.assertEqual(state.state, "missing")
        self.assertIsNone(credentials.api_key())

    def test_the_log_never_holds_it(self):
        credentials.load(fake=False, environ={}, lookup=found())
        root = logging.getLogger()
        before = (root.handlers[:], root.level)
        terminal, sys.stderr = sys.stderr, io.StringIO()
        try:
            path = lifecycle.setup_logging()
            log = logging.getLogger("agora")
            log.info("a request with %s in it", KEY)
            try:
                raise ValueError(f"Illegal header value b'{KEY}'")
            except ValueError:
                log.exception("turn failed")
            printed = sys.stderr.getvalue()
        finally:
            sys.stderr = terminal
            for handler in root.handlers[:]:
                handler.close()
                root.removeHandler(handler)
            for handler in before[0]:
                root.addHandler(handler)
            root.setLevel(before[1])
        for text in (path.read_text(encoding="utf-8"), printed):
            self.assertIn("turn failed", text)
            self.assertIn(credentials.REDACTED, text)
            self.assertNotIn(KEY, text)
            self.assertNotIn("Zq7Zq7", text)

    def test_nothing_sent_to_the_world_holds_it(self):
        credentials.load(fake=False, environ={}, lookup=found())
        sent = []

        class Socket:
            async def send(self, text):
                sent.append(text)

        asyncio.run(Sidecar.send(Socket(), {"type": "error", "message": f"Sidecar error: {KEY}"}))
        self.assertNotIn(KEY, sent[0])


class NoKeyTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        fresh_home()
        os.environ["AGORA_CHECKS"] = "fake"
        self.addCleanup(os.environ.pop, "AGORA_CHECKS", None)
        credentials.reset()
        self.addCleanup(credentials.reset)
        credentials.load(fake=False, environ={}, lookup=lambda: credentials.Lookup(
            problem="there is no Keychain item named anthropic-api-key"))
        # A throwaway repository: a real server's git (publish.py) never touches this checkout or reaches GitHub.
        repo = scratch("repo-")
        subprocess.run(["git", "init", "-q", "-b", "main", str(repo)], check=True)
        os.environ["AGORA_REPO"] = str(repo)
        self.addCleanup(os.environ.pop, "AGORA_REPO", None)
        self.sidecar = Sidecar("secret", fake=False)
        self.server = await serve(self.sidecar.handle, "127.0.0.1", 0)
        self.url = f"ws://127.0.0.1:{self.server.sockets[0].getsockname()[1]}"

    async def asyncTearDown(self):
        self.server.close()
        await self.server.wait_closed()

    async def test_the_server_starts_and_says_how_to_fix_it(self):
        self.assertIsInstance(self.sidecar.agent, NoKeyAgent)
        async with connect(self.url) as ws:
            await ws.send(json.dumps({"type": "auth", "token": "secret"}))
            messages = [json.loads(await asyncio.wait_for(ws.recv(), 2)) for _ in range(2)]
            self.assertEqual([m["type"] for m in messages], ["ready", "server"])
            key = messages[1]["key"]
            self.assertEqual(key["state"], "missing")
            self.assertIn("anthropic-api-key", key["detail"])
            self.assertEqual(key["add_command"], credentials.add_command())
            await ws.send(json.dumps({"type": "say", "contractor_id": "genesis", "text": "hi", "request_id": "r1"}))
            while (reply := json.loads(await asyncio.wait_for(ws.recv(), 2)))["type"] != "error":
                pass
            self.assertEqual(reply["request_id"], "r1")
            self.assertIn("no Anthropic API key", reply["message"])


class RestartWhenIdleTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        fresh_home()
        self.sidecar = Sidecar("secret", fake=True)
        self.server = await serve(self.sidecar.handle, "127.0.0.1", 0)
        self.url = f"ws://127.0.0.1:{self.server.sockets[0].getsockname()[1]}"

    async def asyncTearDown(self):
        self.server.close()
        await self.server.wait_closed()

    async def status(self, ws, state):
        while True:
            message = json.loads(await asyncio.wait_for(ws.recv(), 3))
            if message["type"] == "server" and message["restart"]["state"] == state:
                return message

    async def test_it_waits_for_a_running_task_then_stops_to_be_started_again(self):
        run = await self.sidecar.runs.begin("builder", "task", "Warmer lamps")
        async with connect(self.url) as ws:
            await ws.send(json.dumps({"type": "auth", "token": "secret"}))
            await ws.send(json.dumps({"type": "restart"}))
            waiting = await self.status(ws, "waiting")
            self.assertIn("Mason's task “Warmer lamps”", waiting["restart"]["waiting_for"])
            await asyncio.sleep(3 * lifecycle.IDLE_POLL)
            self.assertFalse(self.sidecar.life.stopping.is_set(), "A running task is never cut short.")
            await self.sidecar.runs.emit(run, {"type": "run.finished", "status": "completed", "detail": "Done."})
            now = await self.status(ws, "now")
            self.assertFalse(now["managed"])
            with self.assertRaises(ConnectionClosed) as closed:
                while True:
                    await asyncio.wait_for(ws.recv(), 5)
            self.assertEqual(closed.exception.rcvd.code, lifecycle.RESTART_CLOSE)
        await asyncio.wait_for(self.sidecar.life.stopping.wait(), 5)
        self.assertEqual(self.sidecar.life.exit_code, lifecycle.RESTART_EXIT)


def free_port() -> int:
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


class LoginItemTests(unittest.TestCase):
    def setUp(self):
        self.root = scratch("login-")
        self.agents = self.root / "LaunchAgents"
        self.home = self.root / "home"
        self.repo = self.root / "repo"
        (self.repo / "sidecar").mkdir(parents=True)
        self.uv = self.root / "bin" / "uv"
        self.uv.parent.mkdir()
        self.uv.write_text("#!/bin/sh\n")
        self.uv.chmod(self.uv.stat().st_mode | stat.S_IXUSR)
        self.port = str(free_port())
        self.calls = []
        self.lines = []

    def launchctl(self, argv):
        self.calls.append(argv)
        return subprocess.CompletedProcess(argv, 0, stdout="", stderr="")

    def test_plist_and_launchctl_lines(self):
        environ = {"UV": str(self.uv), "PATH": "/usr/bin:/bin", "AGORA_PORT": self.port, "AGORA_MODEL": "claude-test",
                   credentials.ENV: KEY, "AGORA_FAKE": "1", "AGORA_RUN_SPEED": "8"}
        code = loginitem.install(kind="launchd", run=self.launchctl, agents=self.agents, home=self.home, repo=self.repo,
                                 environ=environ, out=self.lines.append, pause=0)
        self.assertEqual(code, 0, self.lines)
        target = self.agents / "org.agentagora.server.plist"
        raw = target.read_bytes()
        self.assertNotIn(KEY.encode(), raw, "The API key is never in the plist.")
        plist = plistlib.loads(raw)
        home = self.home.resolve()
        self.assertEqual(plist["Label"], "org.agentagora.server")
        self.assertEqual(plist["ProgramArguments"], [str(self.uv), "run", "--project", str(self.repo / "sidecar"),
                                                     "agora-sidecar"])
        self.assertEqual(plist["WorkingDirectory"], str(self.repo))
        self.assertIs(plist["RunAtLoad"], True)
        self.assertEqual(plist["KeepAlive"], {"SuccessfulExit": False})
        self.assertGreaterEqual(plist["ThrottleInterval"], 10)
        self.assertEqual(plist["StandardOutPath"], str(home / "logs" / "server.log"))
        self.assertEqual(plist["StandardErrorPath"], plist["StandardOutPath"])
        env = plist["EnvironmentVariables"]
        self.assertEqual(env["PATH"].split(":")[0], str(self.uv.parent))
        self.assertIn("/usr/bin", env["PATH"].split(":"))
        self.assertEqual((env["AGORA_HOME"], env["AGORA_PORT"], env["AGORA_MODEL"], env["AGORA_STARTED_BY"]),
                         (str(home), self.port, "claude-test", "login-item"))
        self.assertFalse({"AGORA_FAKE", "AGORA_RUN_SPEED", credentials.ENV} & set(env))
        self.assertTrue((home / "logs").is_dir(), "launchd needs the log's folder to exist.")
        service = f"gui/{os.getuid()}/org.agentagora.server"
        self.assertEqual(self.calls, [["/nonexistent/launchctl", "bootout", service],
                                      ["/nonexistent/launchctl", "enable", service],
                                      ["/nonexistent/launchctl", "bootstrap", f"gui/{os.getuid()}", str(target)]])
        record = json.loads((home / "login-item.json").read_text())
        self.assertEqual((record["plist"], record["port"], record["uv"]), (str(target), int(self.port), str(self.uv)))
        self.assertTrue(loginitem.summary(home)["installed"])

        self.calls.clear()
        self.assertEqual(loginitem.uninstall(kind="launchd", run=self.launchctl, agents=self.agents, home=home, out=self.lines.append), 0)
        self.assertEqual(self.calls, [["/nonexistent/launchctl", "bootout", service]])
        self.assertFalse(target.exists() or (home / "login-item.json").exists())
        self.assertFalse(loginitem.summary(home)["installed"])

    def test_a_dry_run_changes_nothing(self):
        code = loginitem.install(kind="launchd", dry_run=True, run=self.launchctl, agents=self.agents, home=self.home, repo=self.repo,
                                 environ={"UV": str(self.uv)}, out=self.lines.append)
        self.assertEqual(code, 0)
        self.assertEqual(self.calls, [])
        self.assertFalse(self.agents.exists())
        self.assertIn("RunAtLoad", "\n".join(self.lines))

    def test_status_reads_launchd(self):
        printed = ("gui/501/org.agentagora.server = {\n\tactive count = 1\n\tstate = running\n\n\tprogram = uv\n"
                   "\tendpoints = {\n\t\tstate = active\n\t}\n\tpid = 4242\n\tlast exit code = 75\n}\n")
        state = loginitem.launchd_state(lambda argv: subprocess.CompletedProcess(argv, 0, stdout=printed, stderr=""))
        self.assertEqual((state["state"], state["pid"], state["last exit code"]), ("running", "4242", "75"))
        gone = loginitem.launchd_state(lambda argv: subprocess.CompletedProcess(argv, 113, stdout="", stderr="nope"))
        self.assertFalse(gone["loaded"])


class SystemdServiceTests(unittest.TestCase):
    """The login item on Linux: a systemd user unit, against a scratch unit folder and a stand-in systemctl."""

    def setUp(self):
        self.root = scratch("systemd-")
        self.units = self.root / "systemd" / "user"
        self.home = self.root / "home 100%"  # a space and a % sign: both must survive the unit file
        self.repo = self.root / "repo"
        (self.repo / "sidecar").mkdir(parents=True)
        self.uv = self.root / "bin" / "uv"
        self.uv.parent.mkdir()
        self.uv.write_text("#!/bin/sh\n")
        self.uv.chmod(self.uv.stat().st_mode | stat.S_IXUSR)
        self.port = str(free_port())
        self.calls = []
        self.lines = []
        self.active = False

    def systemctl(self, argv):
        self.calls.append(argv)
        if argv[2:3] == ["is-active"]:
            return subprocess.CompletedProcess(argv, 0 if self.active else 3, stdout="", stderr="")
        return subprocess.CompletedProcess(argv, 0, stdout="", stderr="")

    def install(self, **options):
        environ = {"UV": str(self.uv), "PATH": "/nonexistent/bin", "AGORA_PORT": self.port, "AGORA_MODEL": "claude-test",
                   credentials.ENV: KEY, "AGORA_FAKE": "1", "AGORA_RUN_SPEED": "8"}
        return loginitem.install(kind="systemd", run=self.systemctl, units=self.units, home=self.home, repo=self.repo,
                                 environ=environ, out=self.lines.append, pause=0, **options)

    def test_unit_and_systemctl_lines(self):
        self.assertEqual(self.install(), 0, self.lines)
        target = self.units / "agora-sidecar.service"
        text = target.read_text()
        self.assertNotIn(KEY, text, "The API key is never in the unit.")
        home = self.home.resolve()
        lines = text.splitlines()
        self.assertIn("Restart=on-failure", lines)
        self.assertIn("Type=simple", lines)
        self.assertIn("WantedBy=graphical-session.target", lines)
        self.assertIn("StartLimitIntervalSec=0", lines, "It never gives up restarting, as launchd doesn't.")
        restart_sec = [int(line.split("=")[1]) for line in lines if line.startswith("RestartSec=")]
        self.assertEqual(len(restart_sec), 1)
        self.assertGreaterEqual(restart_sec[0], 1, "A server that fails at start can't spin.")
        self.assertIn(f"WorkingDirectory={self.repo}", lines)
        log = str(home / "logs" / "server.log").replace("%", "%%")
        self.assertIn(f"StandardOutput=append:{log}", lines)
        self.assertIn(f"StandardError=append:{log}", lines)
        self.assertIn(f'ExecStart="{self.uv}" "run" "--project" "{self.repo / "sidecar"}" "agora-sidecar"', lines)
        unit = loginitem.read_unit(target)
        env = unit["env"]
        self.assertEqual(env["PATH"].split(":")[0], str(self.uv.parent))
        self.assertIn("/usr/bin", env["PATH"].split(":"))
        self.assertEqual((env["AGORA_HOME"], env["AGORA_PORT"], env["AGORA_MODEL"], env["AGORA_STARTED_BY"]),
                         (str(home), self.port, "claude-test", "login-item"))
        self.assertFalse({"AGORA_FAKE", "AGORA_RUN_SPEED", credentials.ENV} & set(env))
        self.assertTrue((home / "logs").is_dir(), "systemd appends to the log, so its folder must exist.")
        tool = "/nonexistent/systemctl"
        self.assertEqual(self.calls, [[tool, "--user", "is-active", "--quiet", "agora-sidecar.service"],
                                      [tool, "--user", "daemon-reload"],
                                      [tool, "--user", "enable", "agora-sidecar.service"],
                                      [tool, "--user", "restart", "agora-sidecar.service"]])
        record = json.loads((home / "login-item.json").read_text())
        self.assertEqual((record["kind"], record["unit"], record["port"], record["uv"]),
                         ("systemd", str(target), int(self.port), str(self.uv)))
        summary = loginitem.summary(home)
        self.assertTrue(summary["installed"])
        self.assertEqual((summary["kind"], summary["unit"]), ("systemd", str(target)))

        self.calls.clear()
        self.active = True
        self.lines.clear()
        self.assertEqual(loginitem.uninstall(kind="systemd", run=self.systemctl, units=self.units, home=self.root,
                                             out=self.lines.append), 0)
        self.assertEqual(self.calls, [[tool, "--user", "is-active", "--quiet", "agora-sidecar.service"],
                                      [tool, "--user", "disable", "--now", "agora-sidecar.service"],
                                      [tool, "--user", "daemon-reload"]])
        self.assertFalse(target.exists() or (home / "login-item.json").exists(),
                         "The record in the unit's own Hyprtown home goes too.")
        self.assertFalse(loginitem.summary(home)["installed"])
        self.assertIn("Stopped", self.lines[0])

    def test_the_uv_on_path_wins(self):
        """A version manager's uv on PATH (a link that survives an upgrade) wins over the versioned one running this."""
        linked = self.root / "latest" / "bin" / "uv"
        linked.parent.mkdir(parents=True)
        linked.symlink_to(self.uv)
        environ = {"UV": str(self.uv), "PATH": f"{linked.parent}:/nonexistent/bin"}
        code = loginitem.install(kind="systemd", run=self.systemctl, units=self.units, home=self.home, repo=self.repo,
                                 environ=environ, out=self.lines.append, pause=0)
        self.assertEqual(code, 0, self.lines)
        self.assertTrue(loginitem.read_unit(self.units / "agora-sidecar.service")["exec"].startswith(f'"{linked}" "run"'))

    def test_godot_on_path_is_on_the_units_path(self):
        """The sandboxed checks find Godot on the server's PATH (15 October: without it they never ran)."""
        godot = self.root / "mise" / "godot" / "godot"
        godot.parent.mkdir(parents=True)
        godot.write_text("#!/bin/sh\n")
        godot.chmod(0o755)
        environ = {"UV": str(self.uv), "PATH": f"{godot.parent}:/nonexistent/bin"}
        code = loginitem.install(kind="systemd", run=self.systemctl, units=self.units, home=self.home, repo=self.repo,
                                 environ=environ, out=self.lines.append, pause=0)
        self.assertEqual(code, 0, self.lines)
        self.assertIn(str(godot.parent), loginitem.read_unit(self.units / "agora-sidecar.service")["env"]["PATH"].split(":"))

    def test_reinstalling_restarts_its_server(self):
        self.active = True
        self.assertEqual(self.install(), 0, self.lines)
        self.assertEqual(self.calls[-1][2:], ["restart", "agora-sidecar.service"])
        self.assertTrue(any("already installed" in line for line in self.lines), self.lines)

    def test_a_failed_start_says_so(self):
        def refusing(argv):
            self.calls.append(argv)
            code = 1 if argv[2:3] == ["restart"] else (3 if argv[2:3] == ["is-active"] else 0)
            return subprocess.CompletedProcess(argv, code, stdout="", stderr="Unit failed.")
        environ = {"UV": str(self.uv), "PATH": "/nonexistent/bin"}
        code = loginitem.install(kind="systemd", run=refusing, units=self.units, home=self.home, repo=self.repo,
                                 environ=environ, out=self.lines.append, pause=0)
        self.assertEqual(code, 1)
        self.assertIn("Unit failed.", self.lines[-1])

    def test_a_dry_run_changes_nothing(self):
        self.assertEqual(self.install(dry_run=True), 0)
        self.assertEqual(self.calls, [])
        self.assertFalse(self.units.exists() or self.home.exists())
        self.assertIn("Restart=on-failure", "\n".join(self.lines))

    def test_the_default_paths_are_overridable(self):
        self.assertEqual(loginitem.unit_path(), Path(os.environ["AGORA_SYSTEMD_USER"]) / "agora-sidecar.service")
        self.assertEqual(loginitem.systemctl(), "/nonexistent/systemctl")
        with mock.patch.dict(os.environ, {"AGORA_SYSTEMD_USER": "", "XDG_CONFIG_HOME": "/somewhere/config"}):
            self.assertEqual(loginitem.unit_path(), Path("/somewhere/config/systemd/user/agora-sidecar.service"))

    def test_the_platform_picks_the_service_manager(self):
        with mock.patch.object(loginitem.sys, "platform", "darwin"):
            self.assertEqual(loginitem.system(), "launchd")
        with mock.patch.object(loginitem.sys, "platform", "linux"):
            self.assertEqual(loginitem.system(), "systemd")

    def test_status_reads_systemd(self):
        self.assertEqual(self.install(), 0, self.lines)
        shown = ("LoadState=loaded\nUnitFileState=enabled\nActiveState=active\nSubState=running\nMainPID=4242\n"
                 "ExecMainStatus=0\n")
        state = loginitem.systemd_state(lambda argv: subprocess.CompletedProcess(argv, 0, stdout=shown, stderr=""))
        self.assertEqual((state["loaded"], state["enabled"], state["state"], state["pid"]), (True, True, "active", "4242"))
        missing = loginitem.systemd_state(lambda argv: subprocess.CompletedProcess(
            argv, 0, stdout="LoadState=not-found\nActiveState=inactive\n", stderr=""))
        self.assertFalse(missing["loaded"])
        lines = []
        loginitem.status(kind="systemd", run=lambda argv: subprocess.CompletedProcess(argv, 0, stdout=shown, stderr=""),
                         units=self.units, home=self.home, environ={}, out=lines.append)
        said = "\n".join(lines)
        self.assertIn("systemd user service", said)
        self.assertIn("running, pid 4242", said)
        self.assertIn(f"port {self.port}", said)
        self.assertIn("100%", said, "The unit's Hyprtown home reads back as written.")


if __name__ == "__main__":
    unittest.main()
