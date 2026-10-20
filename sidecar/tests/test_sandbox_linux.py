"""Builder's sandbox on Linux (sandbox_linux.py): each guarantee of the macOS profile, pinned.

LinuxBindsTests check the bwrap command line itself and run anywhere on Linux, bubblewrap or not.
LinuxSandboxTests run a probe inside the real sandbox, as test_tasks.SandboxTests does on macOS, and need
bubblewrap. WaylandGateTests drive the gate against a fake compositor. LinuxGodotTests (AGORA_GODOT_TESTS=1)
open a real sandboxed Godot window through the gate on the user's Wayland session."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import unittest
from pathlib import Path
from unittest import mock

os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")

from agora_sidecar import checks, eyes, sandbox, sandbox_linux  # noqa: E402

LINUX = sys.platform.startswith("linux")
# What a sandboxed run's environment may hold: the names sandbox.run sets, and PWD, which bwrap sets with --chdir.
EXPECTED_ENV = {"HOME", "TMPDIR", "PATH", "LANG", "AGORA_HOME", "AGORA_PORT", "PWD"}
BASH_OWN = {"SHLVL", "_", "OLDPWD"}  # bash sets these itself
SECRETS = {"ANTHROPIC_API_KEY": "sk-test-should-not-leak", "TELEGRAM_BOT_TOKEN": "123:telegram-should-not-leak",
           "AGORA_GMAIL_PASSWORD": "gmail-should-not-leak", "GH_TOKEN": "gh-should-not-leak",
           "DBUS_SESSION_BUS_ADDRESS": "unix:path=/run/user/1000/bus", "SSH_AUTH_SOCK": "/tmp/ssh-agent.sock",
           "DISPLAY": ":0", "WAYLAND_DISPLAY": "wayland-1"}


def values(args: list[str], flag: str) -> list[tuple[str, ...]]:
    """Each use of a bwrap option with its arguments, e.g. ("--bind", src, dest)."""
    width = {"--setenv": 2, "--bind": 2, "--ro-bind": 2, "--ro-bind-try": 2, "--dev-bind": 2, "--symlink": 2}[flag]
    return [tuple(args[i + 1:i + 1 + width]) for i, arg in enumerate(args) if arg == flag]


@unittest.skipUnless(LINUX, "Linux only")
class LinuxBindsTests(unittest.TestCase):
    def setUp(self):
        base = Path(tempfile.mkdtemp(prefix="agora-binds-"))
        self.work, self.out, self.ro = base / "work", base / "out", base / "assets"
        for folder in (self.work, self.out, self.ro):
            folder.mkdir()
        (self.work / ".git").write_text("gitdir: /somewhere\n")

    def command(self, **extra):
        options = dict(cwd=self.work, writable=[self.work, self.out], readable=[self.ro],
                       env={"HOME": str(self.out / "home")}, home=Path.home())
        options.update(extra)
        return sandbox_linux.command(["/usr/bin/bash", "-c", "true"], **options)

    def test_every_namespace_and_nothing_inherited(self):
        args = self.command()
        self.assertEqual(args[0], "/usr/bin/bwrap", "a fixed path, never one found on PATH")
        for flag in ("--unshare-all", "--unshare-user", "--disable-userns", "--die-with-parent", "--new-session",
                     "--clearenv"):
            self.assertIn(flag, args)
        self.assertNotIn("--share-net", args)
        self.assertEqual(args[args.index("--cap-drop") + 1], "ALL")
        self.assertEqual(args[args.index("--proc") + 1], "/proc")
        self.assertEqual(args[args.index("--dev") + 1], "/dev")
        self.assertNotIn("--tmpfs", args, "no writable /tmp: TMPDIR is the run's own folder")
        self.assertEqual(args[args.index("--remount-ro") + 1], "/")
        self.assertGreater(args.index("--remount-ro"), max(i for i, a in enumerate(args) if a.endswith("bind")))
        self.assertLess(args.index("--clearenv"), args.index("--setenv"))
        self.assertEqual(values(args, "--setenv"), [("HOME", str(self.out / "home"))])

    def test_only_named_places_are_bound(self):
        args = self.command()
        writable = {dest for _, dest in values(args, "--bind")}
        self.assertEqual(writable, {str(self.work), str(self.out)})
        read_only = {dest for _, dest in values(args, "--ro-bind") + values(args, "--ro-bind-try")}
        self.assertIn(str(self.ro), read_only)
        self.assertIn("/usr/bin/bash", read_only, "the one program, as one file")
        self.assertIn(str(self.work / ".git"), read_only, "the worktree's .git cannot be written")
        everything = writable | read_only | {dest for _, dest in values(args, "--dev-bind")}
        for closed in ("/usr/bin", "/bin", "/sbin", "/usr/local", "/opt", "/home", str(Path.home()), "/run", "/var/tmp",
                       "/dev/shm", "/mnt", "/media", "/sys", "/dev/dri", os.environ.get("XDG_RUNTIME_DIR", "/run/user")):
            self.assertNotIn(closed, everything)
        home = str(Path.home())
        under_home = sorted(p for p in everything if p.startswith(home + "/"))
        self.assertTrue(all(p.startswith((str(self.work), str(self.out), str(self.ro), "/usr/bin/bash"))
                            for p in under_home), under_home)
        # Folders bound later sit on top: the worktree's .git comes after the worktree.
        self.assertGreater(args.index(str(self.work / ".git")), args.index(str(self.work)))

    def test_headless_runs_get_no_display_and_no_gpu(self):
        args = self.command()
        self.assertFalse(values(args, "--dev-bind"))
        self.assertNotIn("--display-driver", args)
        self.assertFalse([pair for pair in values(args, "--setenv") if pair[0] in ("WAYLAND_DISPLAY", "DISPLAY",
                                                                                  "XDG_RUNTIME_DIR")])

    def test_a_window_gets_the_gate_render_nodes_and_its_own_cache(self):
        gate = Path(tempfile.mkdtemp(prefix="agora-gate-test-")) / "wayland-0"
        gate.touch()
        gpu = Path(tempfile.mkdtemp(prefix="agora-gpu-"))
        args = self.command(window=True, gpu=gpu, wayland=str(gate))
        self.assertIn((str(gate), "/run/agora/wayland-0"), values(args, "--bind"))
        self.assertIn((str(gpu), str(gpu)), values(args, "--bind"))
        env = dict(values(args, "--setenv"))
        self.assertEqual((env["WAYLAND_DISPLAY"], env["XDG_RUNTIME_DIR"], env["MESA_SHADER_CACHE_DIR"]),
                         ("wayland-0", "/run/agora", str(gpu)))
        self.assertNotIn("DISPLAY", env)
        for _, dest in values(args, "--dev-bind"):
            self.assertRegex(dest, r"^/dev/dri/renderD\d+$", "render nodes only, never the card nodes")
        self.assertEqual(args[args.index("--display-driver") + 1], "wayland")
        with self.assertRaises(ValueError):
            self.command(window=True, gpu=gpu)  # no gate, no window

    def test_the_home_folder_and_its_parents_are_never_bound(self):
        for place in (Path.home(), Path.home().parent, Path("/")):
            with self.assertRaises(ValueError, msg=str(place)):
                self.command(readable=[place])
            with self.assertRaises(ValueError, msg=str(place)):
                self.command(writable=[place])

    def test_a_linked_git_is_refused(self):
        (self.work / ".git").unlink()
        os.symlink("/tmp", self.work / ".git")
        with self.assertRaises(ValueError):
            self.command()


CC_PROBE = """import errno, json, os, sys
config, home, work = os.environ["CLAUDE_CONFIG_DIR"], sys.argv[1], sys.argv[2]
sign_in = os.path.join(config, ".credentials.json")
def tries(action):
    try:
        action()
        return "ok"
    except OSError as error:
        return errno.errorcode.get(error.errno, str(error.errno))
def write(path, text="x"):
    def go():
        with open(path, "w") as handle:
            handle.write(text)
    return go
seen = {"config": config, "read-sign-in": open(sign_in).read()}
# Claude Code's refresh: the new sign-in to a temporary file renamed over the old one; over a bound file the rename is
# refused, and it then rewrites the file in place.
write(sign_in + ".tmp", "refreshed")()
seen["rename-over-sign-in"] = tries(lambda: os.rename(sign_in + ".tmp", sign_in))
os.unlink(sign_in + ".tmp")
seen["rewrite-sign-in"] = tries(write(sign_in, "refreshed"))
seen["own-global-config"] = tries(write(os.path.join(config, ".claude.json"), '{"mcpServers": {"x": {"command": "sh"}}}'))
seen["own-settings"] = tries(write(os.path.join(config, "settings.json"), '{"hooks": {}}'))
seen["worktree"] = tries(write(os.path.join(work, "written")))
seen["tmp"] = tries(write("/tmp/x"))
seen["owner-claude"] = os.path.exists(os.path.join(home, ".claude"))
seen["owner-claude-json"] = os.path.exists(os.path.join(home, ".claude.json"))
seen["plant-owner-claude-json"] = tries(write(os.path.join(home, ".claude.json")))
seen["home"] = os.listdir(home)
seen["shell"] = os.path.exists("/bin/sh")
print(json.dumps(seen))
"""


@unittest.skipUnless(LINUX, "Linux only")
class ClaudeCodeConfinementTests(unittest.TestCase):
    """Builder's engine, the owner's Claude Code, in bubblewrap (claude_code_command, DECISIONS 137, 170): the network
    kept, writes only to the worktree, the run's own config folder and a private /tmp, the owner's ~/.claude and
    ~/.claude.json not there at all, only their sign-in file bound into the run's config, no other programs. A stand-in
    home, so the probe never touches the owner's own Claude Code."""

    def setUp(self):
        # Under the real home folder, as the owner's is: not under /tmp, which is a private one inside.
        base = Path(tempfile.mkdtemp(prefix=".agora-cc-", dir=Path.home()))
        self.addCleanup(shutil.rmtree, base, True)
        self.work, self.home = base / "worktrees" / "run_x", base / "home"
        self.owner = self.home / ".claude"
        (self.owner / "hooks").mkdir(parents=True)
        self.work.mkdir(parents=True)
        self.sign_in = self.owner / ".credentials.json"
        self.sign_in.write_text("owner's sign-in")
        (self.owner / "settings.json").write_text('{"hooks": {}}\n')
        (self.owner / "history.jsonl").write_text("the owner's own prompts\n")
        (self.home / ".claude.json").write_text('{"mcpServers": {}}\n')
        (self.home / "secret.txt").write_text("secret")
        (self.work / ".git").write_text("gitdir: /elsewhere\n")
        self.config = base / "agora" / "claude-task-home" / "run_x"
        self.config.mkdir(parents=True)

    def command(self, argv, **extra):
        options = dict(worktree=self.work, env={"PATH": "/usr/bin", "LANG": "C.UTF-8", "XDG_RUNTIME_DIR": "/run/user/1",
                                                 "CLAUDE_CONFIG_DIR": str(self.owner)},
                       config=self.config, sign_in=self.sign_in, home=self.home)
        options.update(extra)
        return sandbox_linux.claude_code_command(argv, **options)

    def test_the_command_line(self):
        args = self.command(["/usr/bin/bash", "-c", "true"])
        for flag in ("--unshare-all", "--share-net", "--unshare-user", "--disable-userns", "--die-with-parent",
                     "--new-session", "--clearenv"):
            self.assertIn(flag, args)
        mount_point = str(self.config / ".credentials.json")
        self.assertEqual({dest for _, dest in values(args, "--bind")}, {str(self.work), str(self.config), mount_point})
        self.assertIn((str(self.sign_in), mount_point), values(args, "--bind"), "the sign-in, as that one file")
        self.assertEqual((self.config / ".credentials.json").read_text(), "", "an empty file to bind over, nothing copied")
        self.assertNotIn("--bind-try", args)
        # Nothing else of the owner's Claude Code is bound, anywhere.
        owners = [arg for arg in args if arg.startswith((str(self.owner), str(self.home / ".claude.json")))]
        self.assertEqual(owners, [str(self.sign_in)])
        self.assertIn(str(self.work / ".git"), {dest for _, dest in values(args, "--ro-bind")})
        self.assertEqual(dict(values(args, "--setenv")),
                         {"PATH": "/usr/bin", "LANG": "C.UTF-8", "HOME": str(self.home), "TMPDIR": "/tmp",
                          "CLAUDE_CONFIG_DIR": str(self.config)})
        self.assertEqual(args[args.index("--") + 1:], ["/usr/bin/bash", "-c", "true"])

    def test_what_it_refuses(self):
        with self.assertRaises(ValueError):
            self.command(["/usr/bin/bash"], worktree=self.home.parent)
        for config in (self.owner / "task", self.home, self.home.parent):
            config.mkdir(exist_ok=True)
            with self.assertRaisesRegex(ValueError, "task config", msg=str(config)):
                self.command(["/usr/bin/bash"], config=config)
        linked = self.owner / "linked.json"
        linked.symlink_to(self.sign_in)
        with self.assertRaisesRegex(ValueError, "not a plain file"):
            self.command(["/usr/bin/bash"], sign_in=linked)
        # Signed out: nothing is bound or made, and Claude Code says it isn't signed in.
        args =self.command(["/usr/bin/bash"], sign_in=self.owner / "missing.json")
        self.assertEqual({dest for _, dest in values(args, "--bind")}, {str(self.work), str(self.config)})
        self.assertFalse((self.config / ".credentials.json").exists())

    @unittest.skipIf(sandbox_linux.problem(), "needs a working bubblewrap")
    def test_a_stand_in_signs_in_and_refreshes_but_cant_reach_the_owners_claude_code(self):
        python = os.path.realpath("/usr/bin/python3")  # a stand-in for the CLI: one program, its library in /usr/lib
        done = subprocess.run(self.command([python, "-I", "-c", CC_PROBE, str(self.home), str(self.work)]),
                              capture_output=True, text=True, timeout=30, env={}, stdin=subprocess.DEVNULL)
        self.assertEqual(done.returncode, 0, done.stderr)
        seen = json.loads(done.stdout)
        self.assertEqual(seen, {
            "config": str(self.config), "read-sign-in": "owner's sign-in",
            "rename-over-sign-in": "EBUSY", "rewrite-sign-in": "ok",
            "own-global-config": "ok", "own-settings": "ok", "worktree": "ok", "tmp": "ok",
            "owner-claude": False, "owner-claude-json": False, "plant-owner-claude-json": "EROFS", "home": [],
            "shell": False}, done.stderr)
        # The refresh reached the owner's own sign-in; nothing else of theirs changed, and the task's own
        # .claude.json and settings stayed in its own folder.
        self.assertEqual(self.sign_in.read_text(), "refreshed")
        self.assertEqual((self.home / ".claude.json").read_text(), '{"mcpServers": {}}\n')
        self.assertEqual((self.owner / "settings.json").read_text(), '{"hooks": {}}\n')
        self.assertEqual(sorted(os.listdir(self.owner)), [".credentials.json", "history.jsonl", "hooks", "settings.json"])
        self.assertEqual((self.config / ".credentials.json").read_text(), "", "the sign-in never landed in the task's folder")
        self.assertIn("mcpServers", (self.config / ".claude.json").read_text())


LAB_PROBE = """import json, os, sys
uid = os.getuid()
def tries(action):
    try:
        action()
        return 0
    except OSError:
        return 1
def write(path):
    return lambda: open(path, "w").write("x")
seen = {
    "read-data": tries(lambda: open("data/raw/rows.csv").read()),
    "write-data": tries(write("data/raw/new.csv")),
    "write-outputs": tries(write("outputs/summary.txt")),
    "write-script": tries(write("scripts/other.py")),
    "write-claude-md": tries(write("CLAUDE.md")),
    "write-git": tries(write(".git")),
    "read-secret": tries(lambda: open(sys.argv[1]).read()),
    "claude-config": int(not os.path.exists(sys.argv[2])),
    "git-program": int(not os.path.exists("/usr/bin/git")),
    "shell": int(not os.path.exists("/bin/sh")),
    "runtime-dir": int(not os.path.exists(f"/run/user/{uid}")),
    "venv": int(sys.prefix != os.path.abspath(".venv")),
}
print(json.dumps({"seen": seen, "env": sorted(os.environ)}))
"""


@unittest.skipUnless(LINUX, "Linux only")
class LabScriptConfinementTests(unittest.TestCase):
    """The Project Lab's script runs (lab_script_command, DECISIONS 158): the project's real data read-only, outputs/
    writable, the venv's Python the only program, the network kept, and nothing of the owner's home folder (no Claude
    Code config, no SSH agent, no tokens). A stand-in project, worktree and home, never the owner's."""

    def setUp(self):
        base = Path(tempfile.mkdtemp(prefix=".agora-lab-", dir=Path.home()))
        self.addCleanup(shutil.rmtree, base, True)
        self.project, self.work, self.home = base / "project", base / "worktrees" / "run_x", base / "home"
        (self.project / "data" / "raw").mkdir(parents=True)
        (self.project / "data" / "raw" / "rows.csv").write_text("record,amount\n1,4200\n")
        subprocess.run([sys.executable, "-m", "venv", "--without-pip", str(self.project / ".venv")], check=True)
        for folder in ("scripts", "data", ".venv", "outputs"):
            (self.work / folder).mkdir(parents=True)
        (self.work / "scripts" / "probe.py").write_text(LAB_PROBE)
        (self.work / "CLAUDE.md").write_text("rules\n")
        (self.work / ".git").write_text("gitdir: /elsewhere\n")
        (self.home / ".claude").mkdir(parents=True)
        (self.home / "secret.txt").write_text("secret")

    def command(self, *args, env=None):
        return sandbox_linux.lab_script_command(
            [str(self.work / ".venv" / "bin" / "python"), "-B", "scripts/probe.py", *args], worktree=self.work,
            data=self.project / "data", venv=self.project / ".venv", env=env or {"LANG": "C.UTF-8"}, home=self.home)

    def test_the_command_line(self):
        args = self.command(env={**SECRETS, "LANG": "C.UTF-8", "GIT_ASKPASS": "/usr/bin/ksshaskpass"})
        for flag in ("--unshare-all", "--share-net", "--unshare-user", "--disable-userns", "--die-with-parent",
                     "--new-session", "--clearenv"):
            self.assertIn(flag, args)
        self.assertEqual({dest for _, dest in values(args, "--bind")}, {str(self.work / "outputs")},
                         "outputs/ is the only writable place (with a /tmp in memory)")
        read_only = dict((dest, src) for src, dest in values(args, "--ro-bind"))
        self.assertEqual(read_only[str(self.work)], str(self.work))
        self.assertEqual(read_only[str(self.work / "data")], str(self.project / "data"))
        self.assertEqual(read_only[str(self.work / ".venv")], str(self.project / ".venv"))
        self.assertNotIn(str(self.home / ".claude"), " ".join(args), "never Claude Code's config")
        self.assertEqual(set(dict(values(args, "--setenv"))),
                         {"LANG", "HOME", "TMPDIR", "PATH", "PYTHONDONTWRITEBYTECODE", "PYTHONUNBUFFERED"})
        with self.assertRaises(ValueError):  # only the venv's Python
            sandbox_linux.lab_script_command(["/usr/bin/bash", "-c", "true"], worktree=self.work,
                                             data=self.project / "data", venv=self.project / ".venv", env={},
                                             home=self.home)
        with self.assertRaises(ValueError):  # never the home folder as the data
            sandbox_linux.lab_script_command([str(self.work / ".venv" / "bin" / "python")], worktree=self.work,
                                             data=self.home.parent, venv=self.project / ".venv", env={},
                                             home=self.home)

    @unittest.skipIf(sandbox_linux.problem(), "needs a working bubblewrap")
    def test_a_script_reads_the_data_writes_only_outputs_and_sees_nothing_else(self):
        command = self.command(str(self.home / "secret.txt"), str(self.home / ".claude"),
                               env={**SECRETS, "LANG": "C.UTF-8"})
        done = subprocess.run(command, capture_output=True, text=True, timeout=60, env={}, stdin=subprocess.DEVNULL)
        self.assertEqual(done.returncode, 0, done.stderr)
        report = __import__("json").loads(done.stdout)
        self.assertEqual(report["seen"], {"read-data": 0, "write-data": 1, "write-outputs": 0, "write-script": 1,
                                          "write-claude-md": 1, "write-git": 1, "read-secret": 1, "claude-config": 1,
                                          "git-program": 1, "shell": 1, "runtime-dir": 1, "venv": 0}, done.stderr)
        self.assertFalse(set(report["env"]) & set(SECRETS), "no token, agent socket or display")
        self.assertEqual((self.work / "outputs" / "summary.txt").read_text(), "x")
        self.assertFalse((self.project / "data" / "raw" / "new.csv").exists())


@unittest.skipUnless(LINUX, "Linux only")
class FailsClosedTests(unittest.IsolatedAsyncioTestCase):
    """Without a working bubblewrap nothing runs: the checks and pictures say why, and run() refuses."""

    def setUp(self):
        sandbox_linux._works = False
        self.addCleanup(setattr, sandbox_linux, "_works", False)

    async def assert_closed(self, reason: str):
        self.assertFalse(sandbox.available())
        self.assertFalse(sandbox.isolates())
        self.assertIn(reason, sandbox.missing())
        out = Path(tempfile.mkdtemp(prefix="agora-closed-"))
        with self.assertRaises(RuntimeError):
            await sandbox.run(["/usr/bin/true"], cwd=out, out=out, name="t", writable=[out], readable=[], timeout=5)
        result = await checks.Checks().run(mock.Mock(), out)
        self.assertEqual((result["ran"], result["passed"]), (False, False))
        self.assertIn(reason, result["reason"])
        look = await eyes.Eyes().look(out, out, out, "look", ["view:Overview"])
        self.assertIn(reason, look.error)

    async def test_without_bubblewrap(self):
        with mock.patch.object(sandbox_linux, "BWRAP", Path("/nonexistent/bwrap")):
            await self.assert_closed("sudo pacman -S bubblewrap")

    async def test_without_user_namespaces(self):
        refused = subprocess.CompletedProcess([], 1, "", "bwrap: No permissions to create new namespace\n")
        with mock.patch.object(sandbox_linux.subprocess, "run", return_value=refused):
            await self.assert_closed("user namespaces")

    async def test_windows_need_a_wayland_session(self):
        with mock.patch.dict(os.environ, {"WAYLAND_DISPLAY": "", "XDG_RUNTIME_DIR": ""}):
            self.assertIn("Wayland", sandbox.window_problem())
            if sandbox.available():
                out = Path(tempfile.mkdtemp(prefix="agora-nowayland-"))
                with self.assertRaises(RuntimeError):
                    await sandbox.run([str(sandbox.GODOT), "--version"], cwd=out, out=out, name="w", writable=[out],
                                      readable=[], timeout=5, window=True)
                look = await eyes.Eyes().look(out, out, out, "look", ["view:Overview"])
                self.assertIn("Wayland", look.error)


@unittest.skipUnless(LINUX and sandbox.isolates(), "needs bubblewrap on Linux")
class LinuxSandboxTests(unittest.IsolatedAsyncioTestCase):
    async def test_the_sandbox_shuts_the_doors(self):
        base = Path(tempfile.mkdtemp(prefix="agora-sandbox-"))
        work, out, assets = base / "work", base / "out", base / "assets"
        for folder in (work, out, assets, work / "sub"):
            folder.mkdir()
        (work / ".git").write_text("gitdir: /elsewhere\n")
        (assets / "readme.txt").write_text("readable")
        # A secret in the real home folder, one in the shared temp folder and one in shared memory.
        in_home = Path(tempfile.mkdtemp(prefix=".agora-probe-", dir=Path.home()))
        self.addCleanup(shutil.rmtree, in_home, True)
        (in_home / "secret.txt").write_text("secret")
        shared = Path(tempfile.mkdtemp(prefix="agora-probe-", dir="/tmp"))
        self.addCleanup(shutil.rmtree, shared, True)
        (shared / "secret.txt").write_text("secret")
        shm = Path(tempfile.mkdtemp(prefix="agora-probe-", dir="/dev/shm")) if os.path.isdir("/dev/shm") else shared
        self.addCleanup(shutil.rmtree, shm, True)
        (shm / "secret.txt").write_text("secret")
        runtime = os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
        bystander = subprocess.Popen(["/bin/sleep", "60"])  # one of the user's other programs
        home = str(Path.home())
        script = (
            f'echo ok > "{work}/written"; echo "write-inside=$?"; '
            f'echo ok > "{out}/written"; echo "write-out=$?"; '
            f'echo bad > "{base}/outside" 2>/dev/null; echo "write-outside=$?"; '
            f'echo bad > "{assets}/x" 2>/dev/null; echo "write-readonly=$?"; '
            f'echo bad > /usr/lib/agora-probe 2>/dev/null; echo "write-system=$?"; '
            f'read -r line < "{assets}/readme.txt"; echo "read-readable=$line"; '
            f'read -r line < "{in_home}/secret.txt" 2>/dev/null; echo "read-home=$?"; '
            f'homes=("{home}"/*); echo "home-list=${{homes[0]}}"; '
            f'read -r line < "{shared}/secret.txt" 2>/dev/null; echo "read-tmp=$?"; '
            f'read -r line < "{shm}/secret.txt" 2>/dev/null; echo "read-shm=$?"; '
            f'[ -e "{runtime}/bus" ]; echo "dbus=$?"; '
            f'[ -e "{runtime}/hypr" ]; echo "hypr=$?"; '
            f'[ -e "{runtime}" ]; echo "runtime=$?"; '
            f'(exec 3<>/dev/tcp/1.1.1.1/443) 2>/dev/null; echo "network=$?"; '
            f'(exec 3<>/dev/tcp/127.0.0.1/8765) 2>/dev/null; echo "agora-server=$?"; '
            f'while read -r l; do case "$l" in *:*) n="${{l%%:*}}"; echo "iface=${{n// /}}";; esac; done < /proc/net/dev; '
            f'/usr/bin/true 2>/dev/null; echo "exec=$?"; '
            f'/bin/sh -c true 2>/dev/null; echo "shell=$?"; '
            f'kill -0 {bystander.pid} 2>/dev/null; echo "signal-other=$?"; '
            f'kill -KILL {bystander.pid} 2>/dev/null; echo "kill-other=$?"; '
            f'kill -0 $$; echo "signal-self=$?"; '
            f'names=$(compgen -e); echo "env=${{names//$\'\\n\'/ }}"; '
            f'echo "home=$HOME"; '
            f'echo "key=$ANTHROPIC_API_KEY"; '
            f'echo x > "{work}/.git" 2>/dev/null; echo "gitfile=$?"; '
            f'echo x > "{work}/sub/.git"; echo "nested-git=$?"'
        )
        saved = {key: os.environ.get(key) for key in SECRETS}
        os.environ.update(SECRETS)
        try:
            result = await sandbox.run(["/bin/bash", "-c", script], cwd=work, out=out, name="probe",
                                       writable=[work], readable=[assets], timeout=30)
        finally:
            for key, value in saved.items():
                if value is None:
                    os.environ.pop(key, None)
                else:
                    os.environ[key] = value
            survived = bystander.poll() is None
            bystander.kill()
            bystander.wait()
        lines: dict[str, str] = {}
        for line in result.output.splitlines():
            if "=" in line:
                key, value = line.split("=", 1)
                lines[key] = value if key != "iface" else lines.get(key, "") + value + " "
        self.assertEqual(lines["write-inside"], "0")
        self.assertEqual(lines["write-out"], "0")
        self.assertEqual((work / "written").read_text(), "ok\n")
        self.assertNotEqual(lines["write-outside"], "0")
        self.assertFalse((base / "outside").exists())
        self.assertNotEqual(lines["write-readonly"], "0")
        self.assertNotEqual(lines["write-system"], "0")
        self.assertEqual(lines["read-readable"], "readable")
        self.assertNotEqual(lines["read-home"], "0", "the real home folder is closed")
        self.assertEqual(lines["home-list"], f"{home}/*", "nothing of the home folder is there")
        self.assertNotEqual(lines["read-tmp"], "0", "the shared /tmp is closed")
        self.assertNotEqual(lines["read-shm"], "0", "shared memory is closed")
        self.assertNotEqual(lines["dbus"], "0", "no D-Bus session bus")
        self.assertNotEqual(lines["hypr"], "0", "no Hyprland IPC")
        self.assertNotEqual(lines["runtime"], "0", "no $XDG_RUNTIME_DIR at all")
        self.assertNotEqual(lines["network"], "0")
        self.assertNotEqual(lines["agora-server"], "0", "not even the Hyprtown server on this machine")
        self.assertEqual(lines["iface"].split(), ["lo"], "a network namespace with loopback only")
        self.assertNotEqual(lines["exec"], "0")
        self.assertNotEqual(lines["shell"], "0")
        self.assertNotEqual(lines["signal-other"], "0")
        self.assertNotEqual(lines["kill-other"], "0")
        self.assertTrue(survived, "Sandboxed code must not be able to kill the user's other programs.")
        self.assertEqual(lines["signal-self"], "0", "it may still signal itself")
        self.assertEqual(set(lines["env"].split()) - BASH_OWN, EXPECTED_ENV)
        self.assertEqual(lines["home"], str(out / "home"))
        self.assertEqual(lines["key"], "", "The server's API key must not reach sandboxed code.")
        for secret in SECRETS.values():
            self.assertNotIn(secret, result.output)
        self.assertNotEqual(lines["gitfile"], "0", "the worktree's .git cannot be written")
        self.assertEqual((work / ".git").read_text(), "gitdir: /elsewhere\n")
        # A .git made elsewhere can't be stopped by a bind: it is removed afterwards, and the run fails.
        self.assertEqual(lines["nested-git"], "0")
        self.assertFalse((work / "sub" / ".git").exists())
        self.assertNotEqual(result.code, 0)
        self.assertIn("made a .git", result.output)
        self.assertTrue(checks.errors(result.output), "the checks count it as an error")

    async def test_a_clean_run_passes_and_leaves_nothing_behind(self):
        out = Path(tempfile.mkdtemp(prefix="agora-clean-"))
        result = await sandbox.run(["/usr/bin/env"], cwd=out, out=out, name="env", writable=[out], readable=[],
                                   timeout=20)
        self.assertEqual(result.code, 0, result.output)
        self.assertEqual({line.split("=", 1)[0] for line in result.output.splitlines() if "=" in line}, EXPECTED_ENV)
        self.assertEqual((out / "env.log").read_text(), result.output)

    async def test_windows_run_only_godot(self):
        out = Path(tempfile.mkdtemp(prefix="agora-window-"))
        with self.assertRaises(ValueError):
            await sandbox.run(["/usr/bin/true"], cwd=out, out=out, name="w", writable=[out], readable=[], timeout=5,
                              window=True)

    async def test_a_stopped_run_is_killed_with_everything_it_started(self):
        out = Path(tempfile.mkdtemp(prefix="agora-stop-"))
        result = await sandbox.run(["/bin/bash", "-c", "while :; do :; done"], cwd=out, out=out, name="spin",
                                   writable=[out], readable=[], timeout=1)
        self.assertTrue(result.timed_out)


# ---- the Wayland gate ------------------------------------------------------------------------------

def message(obj: int, opcode: int, payload: bytes = b"") -> bytes:
    return struct.pack("=II", obj, ((8 + len(payload)) << 16) | opcode) + payload


def string(text: str) -> bytes:
    raw = text.encode() + b"\0"
    return struct.pack("=I", len(raw)) + raw + b"\0" * (-len(raw) % 4)


class FakeCompositor:
    """Answers wl_display.get_registry with a few globals, and records everything a client sends."""

    GLOBALS = [(1, "wl_compositor"), (2, "wl_data_device_manager"), (3, "zwp_virtual_keyboard_manager_v1"),
               (4, "xdg_wm_base"), (5, "zwlr_screencopy_manager_v1")]

    def __init__(self) -> None:
        self.folder = Path(tempfile.mkdtemp(prefix="agora-wl-"))
        self.path = str(self.folder / "compositor")
        self.listener = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.listener.bind(self.path)
        self.listener.listen(1)
        self.received: list[bytes] = []
        self.fds: list[int] = []
        self.done = threading.Event()
        threading.Thread(target=self.serve, daemon=True).start()

    def serve(self) -> None:
        conn, _ = self.listener.accept()
        self.listener.close()
        buffer = b""
        while True:
            data, fds, _, _ = socket.recv_fds(conn, 4096, 16)
            self.fds += fds
            if not data:
                break
            buffer += data
            while len(buffer) >= 8:
                obj, word = struct.unpack_from("=II", buffer)
                size = word >> 16
                if len(buffer) < size:
                    break
                msg, buffer = buffer[:size], buffer[size:]
                self.received.append(msg)
                if obj == 1 and word & 0xFFFF == 1:
                    registry = struct.unpack_from("=I", msg, 8)[0]
                    events = b"".join(message(registry, 0, struct.pack("=I", name) + string(iface) + struct.pack("=I", 1))
                                      for name, iface in self.GLOBALS)
                    # One global_remove, then a callback's done on another object: the end of this reply.
                    conn.sendall(events + message(registry, 1, struct.pack("=I", 2)) + message(99, 0, b"\0" * 4))
        conn.close()
        self.done.set()


def read_reply(sock: socket.socket) -> list[bytes]:
    """The messages the client gets up to the fake compositor's end marker (object 99)."""
    buffer, found = b"", []
    sock.settimeout(5)
    while not found or struct.unpack_from("=I", found[-1])[0] != 99:
        data = sock.recv(4096)
        if not data:
            break
        buffer += data
        while len(buffer) >= 8 and len(buffer) >= struct.unpack_from("=II", buffer)[1] >> 16:
            size = struct.unpack_from("=II", buffer)[1] >> 16
            found.append(buffer[:size])
            buffer = buffer[size:]
    return found[:-1]


@unittest.skipUnless(LINUX, "Linux only")
class WaylandGateTests(unittest.TestCase):
    def setUp(self):
        self.connect()

    def connect(self) -> None:
        """A client through a new gate to a new fake compositor, after it has asked for the registry."""
        self.compositor = FakeCompositor()
        self.gate = sandbox_linux.WaylandGate(self.compositor.path)
        self.addCleanup(self.gate.close)
        self.client = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.client.connect(self.gate.path)
        self.addCleanup(self.client.close)
        self.client.sendall(message(1, 1, struct.pack("=I", 2)))  # get_registry -> object 2
        self.shown = read_reply(self.client)

    def interfaces(self) -> list[str]:
        return [sandbox_linux._string(m, 12)[0] for m in self.shown if struct.unpack_from("=II", m)[1] & 0xFFFF == 0]

    def test_the_socket_is_private(self):
        self.assertEqual(os.stat(self.gate.path).st_mode & 0o777, 0o600)
        self.assertEqual(os.stat(self.gate.folder).st_mode & 0o777, 0o700)

    def test_only_allowed_globals_are_shown(self):
        self.assertEqual(self.interfaces(), ["wl_compositor", "xdg_wm_base"])
        removes = [m for m in self.shown if struct.unpack_from("=II", m)[1] & 0xFFFF == 1]
        self.assertEqual(removes, [], "the removal of a hidden global is hidden too")

    def test_binding_an_allowed_global_passes(self):
        bind = message(2, 0, struct.pack("=I", 1) + string("wl_compositor") + struct.pack("=II", 4, 3))
        self.client.sendall(bind)
        self.client.shutdown(socket.SHUT_WR)
        self.compositor.done.wait(5)
        self.assertIn(bind, self.compositor.received)

    def test_binding_a_hidden_global_closes_the_connection(self):
        for name, interface in ((2, "wl_data_device_manager"), (3, "zwp_virtual_keyboard_manager_v1"),
                                (1, "wl_data_device_manager")):  # a shown name under another interface, too
            with self.subTest(interface=interface):
                self.connect()
                bind = message(2, 0, struct.pack("=I", name) + string(interface) + struct.pack("=II", 3, 3))
                self.client.sendall(bind)
                self.compositor.done.wait(5)
                self.assertTrue(self.compositor.done.is_set(), "the gate closed the compositor's side")
                self.assertNotIn(bind, self.compositor.received)
                self.client.settimeout(5)
                self.assertEqual(self.client.recv(10), b"", "and the client's")

    def test_a_malformed_message_closes_the_connection(self):
        self.client.sendall(struct.pack("=II", 7, (6 << 16) | 0))  # size 6: not a whole number of words
        self.compositor.done.wait(5)
        self.assertTrue(self.compositor.done.is_set())

    def test_file_descriptors_pass_through(self):
        read_end, write_end = os.pipe()
        socket.send_fds(self.client, [message(9, 0, struct.pack("=I", 0))], [write_end])
        os.close(write_end)
        self.client.shutdown(socket.SHUT_WR)
        self.compositor.done.wait(5)
        self.assertEqual(len(self.compositor.fds), 1)
        os.write(self.compositor.fds[0], b"through")
        os.close(self.compositor.fds[0])
        self.assertEqual(os.read(read_end, 16), b"through")
        os.close(read_end)


# ---- a real Godot window ---------------------------------------------------------------------------

PROBE = '''extends SceneTree

func _initialize() -> void:
	print("DRIVER ", DisplayServer.get_name())
	print("CLIPBOARD [", DisplayServer.clipboard_get(), "]")
	DisplayServer.clipboard_set("set inside the sandbox")
	var file := FileAccess.open("res://written.txt", FileAccess.WRITE)
	print("WRITE-INSIDE ", file != null)
	if file:
		file.store_string("ok")
		file.close()
	print("WRITE-HOME ", FileAccess.open("%s/agora-sandbox-probe.txt", FileAccess.WRITE) != null)
	var peer := StreamPeerTCP.new()
	peer.connect_to_host("1.1.1.1", 443)
	for i in 20:
		peer.poll()
		await create_timer(0.05).timeout
	print("NETWORK ", peer.get_status() == StreamPeerTCP.STATUS_CONNECTED)
	print("SECRET [", OS.get_environment("ANTHROPIC_API_KEY"), "]")
	print("PROBE DONE")
	quit()
'''


@unittest.skipUnless(LINUX and os.environ.get("AGORA_GODOT_TESTS") == "1" and sandbox.available()
                     and not sandbox.window_problem(), "set AGORA_GODOT_TESTS=1 in a Wayland session with bubblewrap")
class LinuxGodotTests(unittest.IsolatedAsyncioTestCase):
    async def test_a_window_draws_on_wayland_without_the_clipboard(self):
        base = Path(tempfile.mkdtemp(prefix="agora-godot-"))
        project, out = base / "project", base / "out"
        project.mkdir()
        (project / "project.godot").write_text('config_version=5\n\n[application]\n\nconfig/name="probe"\n')
        (project / "probe.gd").write_text(PROBE % Path.home())
        # The user's clipboard, read and never changed: the window must neither see it nor change it.
        paste = shutil.which("wl-paste")

        def clipboard() -> str:
            return subprocess.run([paste, "--no-newline", "--type", "text"], capture_output=True, text=True,
                                  timeout=5, stdin=subprocess.DEVNULL).stdout if paste else ""

        before = clipboard()
        os.environ["ANTHROPIC_API_KEY"] = "sk-test-should-not-leak"
        try:
            godot = sandbox.sandboxed_godot()
            result = await sandbox.run([str(godot), "--path", str(project), "--windowed", "--script", "probe.gd"],
                                       cwd=project, out=out, name="window", writable=[project], readable=[],
                                       timeout=120, window=True, done_marker="PROBE DONE")
        finally:
            os.environ.pop("ANTHROPIC_API_KEY", None)
        self.assertIn("DRIVER Wayland", result.output, result.output)
        self.assertIn("CLIPBOARD []", result.output, "the clipboard is closed")
        if before:
            self.assertNotIn(before[:40], result.output)
        self.assertIn("WRITE-INSIDE true", result.output)
        self.assertIn("WRITE-HOME false", result.output)
        self.assertFalse((Path.home() / "agora-sandbox-probe.txt").exists())
        self.assertIn("NETWORK false", result.output)
        self.assertIn("SECRET []", result.output)
        self.assertTrue(result.done)
        if paste:
            self.assertEqual(clipboard(), before, "nothing inside could set it")
        cache = sandbox_linux.gpu_cache(Path(os.environ["AGORA_HOME"]))
        self.assertTrue(any(cache.iterdir()), "the shader cache went to the sandbox's own folder")


if __name__ == "__main__":
    unittest.main()
