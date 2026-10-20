"""The Workshop's terminal (terminal.py, DECISIONS 274), with Hyprland, foot and /proc faked: it opens hidden
and never focused, goes over the glass to the pixel only for the game's own window and a framed glass, hides when focus
leaves it, follows a move and hides on a resize, says where it can't be done, and never writes into the terminal."""
import support  # noqa: F401  (first: temporary folders)

import ast
import asyncio
import inspect
import os
import tempfile
import unittest
from pathlib import Path

from agora_sidecar import terminal
from agora_sidecar.terminal import (DISPATCHERS, Hypr, Refused, Terminal, lua_string, placement, sessions_from,
                                    terminal_command)

GAME = "0x5551"
TERM = "0x7771"
GAME_PID = 4242
SERVER_PORT = 8765
PEER_PORT = 54321
INODE = "98765"


class World:
    """A world's connection as the server sees it."""
    local_address = ("127.0.0.1", SERVER_PORT)
    remote_address = ("127.0.0.1", PEER_PORT)


class FakeHypr(Hypr):
    """Hyprland as the module sees it: the window list, the dispatches and execs it was asked for."""

    def __init__(self):
        super().__init__({"XDG_RUNTIME_DIR": "/run/user/1000"})
        self.windows = [{"address": GAME, "pid": GAME_PID, "class": "Hyprtown", "mapped": True, "at": [12, 38],
                         "size": [2536, 1390], "workspace": {"id": 3, "name": "3"}, "fullscreen": 0, "monitor": 1},
                        {"address": "0x9991", "pid": 1, "class": "foot", "mapped": True, "at": [0, 0],
                         "size": [800, 600], "workspace": {"id": 1, "name": "1"}, "fullscreen": 0, "monitor": 0}]
        self.calls: list[tuple] = []

    def instance(self):
        return Path("/run/user/1000/hypr/sig")

    async def clients(self):
        return [dict(window) for window in self.windows]

    async def _hyprctl(self, *args):
        self.calls.append(args)
        if args[0] == "eval":
            app = args[1].split("--app-id=")[1].split(" ")[0]
            self.windows.append({"address": TERM, "pid": 7000, "class": app, "mapped": True, "at": [900, 500],
                                 "size": [700, 500], "workspace": {"id": -98, "name": "special:" + app}, "fullscreen": 0})
        if args[0] == "dispatch":
            window = self.find(TERM)
            text = args[1]
            if window is not None and text.startswith("hl.dsp.window.move(") and "x = " in text:
                window["at"] = [int(text.split("x = ")[1].split(",")[0]), int(text.split("y = ")[1].split(" ")[0])]
            elif window is not None and text.startswith("hl.dsp.window.resize("):
                window["size"] = [int(text.split("x = ")[1].split(",")[0]), int(text.split("y = ")[1].split(" ")[0])]
            elif window is not None and text.startswith("hl.dsp.window.move(") and "workspace = " in text:
                name = text.split('workspace = "')[1].split('"')[0]
                window["workspace"] = {"id": int(name) if name.isdigit() else -98, "name": name}
        return "ok"

    def find(self, address):
        return next((window for window in self.windows if window["address"] == address), None)

    def dispatched(self):
        return [call[1] for call in self.calls if call[0] == "dispatch"]


def fake_proc(root: Path) -> Path:
    """A /proc where the game (GAME_PID) holds the client end of the world's connection."""
    (root / "net").mkdir(parents=True)
    line = (f"   0: 0100007F:{PEER_PORT:04X} 0100007F:{SERVER_PORT:04X} 01 00000000:00000000 00:00000000 00000000  "
            f"1000        0 {INODE} 1 0000000000000000 20 4 30 10 -1")
    (root / "net" / "tcp").write_text("  sl  local_address rem_address   st ...\n" + line + "\n")
    (root / "net" / "tcp6").write_text("  sl  local_address ...\n")
    (root / str(GAME_PID) / "fd").mkdir(parents=True)
    os.symlink(f"socket:[{INODE}]", root / str(GAME_PID) / "fd" / "17")
    (root / "1" / "fd").mkdir(parents=True)
    return root


async def no_wait(_seconds):
    await asyncio.sleep(0)


# The framed glass as the world sends it: 0.76 of the window's width, in its middle.
GLASS = [304.3, 166.8, 1927.4, 1056.4]
WINDOW = [2536, 1390]


class TerminalTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.proc = fake_proc(Path(tempfile.mkdtemp()))
        self.hypr = FakeHypr()
        self.heard: list[dict] = []

        async def broadcast(payload):
            self.heard.append(payload)

        self.terminal = Terminal(broadcast, port=SERVER_PORT, environ={"HOME": "/home/me"}, hypr=self.hypr,
                                 which=lambda name: "/usr/bin/" + name, proc=self.proc, platform="linux",
                                 sleep=no_wait)
        self.terminal.watching = True  # Hyprland's events are heard (start() would connect to them)
        self.world = World()

    async def test_opens_hidden_and_unfocused_then_lies_over_the_glass_to_the_pixel(self):
        answer = await self.terminal.show(self.world, GLASS, WINDOW)
        self.assertEqual(answer["answer"], "shown", answer)
        execs = [call for call in self.hypr.calls if call[0] == "eval"]
        self.assertEqual(len(execs), 1, "One window, opened once.")
        lua = execs[0][1]
        for rule in ("no_initial_focus = true", "no_follow_mouse = true", "focus_on_activate = false", "float = true",
                     "border_size = 0", "rounding = 0", "no_shadow = true", "no_anim = true",
                     '"1 override 1 override"', f'workspace = "special:agora-terminal-{SERVER_PORT} silent"'):
            self.assertIn(rule, lua)
        self.assertIn(f"tmux -L agora-{SERVER_PORT} start-server", lua)
        self.assertIn("new-session -A -s claude", lua)
        window = self.hypr.find(TERM)
        # 12 + round(304.3) .. 12 + round(304.3 + 1927.4); 38 + round(166.8) .. 38 + round(166.8 + 1056.4).
        self.assertEqual((window["at"], window["size"]), ([316, 205], [1928, 1056]))
        self.assertEqual(window["workspace"]["name"], "3", "On the game's workspace.")
        dispatched = self.hypr.dispatched()
        self.assertTrue(any('prop = "opacity_override", value = "1"' in text for text in dispatched),
                        "Opaque as its own property too (a config reload keeps it).")
        self.assertTrue(all(text.startswith(DISPATCHERS) and f'window = "address:{TERM}"' in text for text in dispatched),
                        "Only its own window, only the allowed dispatchers.")
        self.assertEqual(self.heard[-1]["state"], "shown")
        # Shown again (the world framed the glass anew): no second window.
        await self.terminal.show(self.world, GLASS, WINDOW)
        self.assertEqual(len([call for call in self.hypr.calls if call[0] == "eval"]), 1)

    async def test_never_shown_while_nothing_hears_focus_leave_it(self):
        self.terminal.watching = False
        answer = await self.terminal.show(self.world, GLASS, WINDOW)
        self.assertEqual(answer["answer"], "refused")
        self.assertIn("isn't hearing Hyprland", answer["detail"])
        self.assertEqual(self.hypr.calls, [])

    async def test_only_the_framed_glass_in_the_game_s_own_window(self):
        for rect, why in (([0, 0, 900, 500], "small"), ([600, 166.8, 1927.4, 1056.4], "middle"),
                          ([-50, 166.8, 2700, 1056.4], "inside"), (["a", 1, 2, 3], "where the glass")):
            answer = await self.terminal.show(self.world, rect, WINDOW)
            self.assertEqual(answer["answer"], "refused")
            self.assertIn(why, answer["detail"])
        resizing = await self.terminal.show(self.world, GLASS, [2536, 1100])
        self.assertEqual((resizing["answer"], resizing["reason"]), ("refused", "moved"))
        stranger = World()
        stranger.remote_address = ("127.0.0.1", 40000)  # a connection no window's process holds
        self.assertIn("couldn't find the game's window", (await self.terminal.show(stranger, GLASS, WINDOW))["detail"])
        self.assertFalse([call for call in self.hypr.calls if call[0] in ("eval", "dispatch")], "Nothing opened.")

    async def test_focus_leaving_hides_it_and_the_owner_s_click_keeps_it(self):
        await self.terminal.show(self.world, GLASS, WINDOW)
        await self.terminal.event("activewindowv2>>" + GAME[2:])
        self.assertEqual(self.terminal.state, "shown", "The game keeps the focus it had: nothing changes.")
        await self.terminal.event("activewindowv2>>" + TERM[2:])
        self.assertTrue(self.terminal.snapshot()["focused"], "The owner clicked into it.")
        await self.terminal.event("activewindowv2>>" + GAME[2:])
        self.assertEqual((self.terminal.state, self.terminal.reason), ("hidden", "focus"))
        self.assertEqual(self.hypr.find(TERM)["workspace"]["name"], f"special:agora-terminal-{SERVER_PORT}",
                         "Out of sight, still running.")
        await self.terminal.show(self.world, GLASS, WINDOW)
        await self.terminal.event("activewindowv2>>" + "9991")
        self.assertEqual((self.terminal.state, self.terminal.reason), ("hidden", "focus"),
                         "From the game to another window hides it too.")

    async def test_a_move_follows_and_a_resize_or_full_screen_hides(self):
        await self.terminal.show(self.world, GLASS, WINDOW)
        self.hypr.find(GAME)["at"] = [112, 88]
        await self.terminal.check()
        self.assertEqual((self.terminal.state, self.hypr.find(TERM)["at"]), ("shown", [416, 255]))
        self.hypr.find(GAME)["workspace"] = {"id": 4, "name": "4"}
        await self.terminal.check()
        self.assertEqual(self.hypr.find(TERM)["workspace"]["name"], "4", "It goes with the game to its workspace.")
        self.hypr.find(GAME)["fullscreen"] = 2
        self.hypr.find(GAME)["size"] = [2560, 1440]
        await self.terminal.check()
        self.assertEqual((self.terminal.state, self.terminal.reason), ("hidden", "moved"))

    async def test_closed_comes_back_and_a_world_that_goes_takes_it_away(self):
        await self.terminal.show(self.world, GLASS, WINDOW)
        self.hypr.windows.remove(self.hypr.find(TERM))
        await self.terminal.event("closewindow>>" + TERM[2:])
        self.assertEqual((self.terminal.state, self.terminal.reason, self.terminal.address), ("hidden", "closed", ""))
        await self.terminal.show(self.world, GLASS, WINDOW)
        self.assertEqual(len([call for call in self.hypr.calls if call[0] == "eval"]), 2, "A new foot attaches.")
        await self.terminal.left(World())
        self.assertEqual(self.terminal.state, "shown", "Another world's leaving changes nothing.")
        await self.terminal.left(self.world)
        self.assertEqual((self.terminal.state, self.terminal.reason), ("hidden", "left"))

    async def test_elsewhere_it_says_so_and_touches_nothing(self):
        for platform, environ, fake, words in (("darwin", {}, False, "only under Hyprland on Linux"),
                                               ("linux", {}, True, "offline test server"),
                                               ("linux", {"AGORA_TERMINAL": "0"}, False, "turned off")):
            here = Terminal(lambda payload: asyncio.sleep(0), fake=fake, environ=environ, hypr=self.hypr,
                            which=lambda name: "/usr/bin/" + name, proc=self.proc, platform=platform)
            snapshot = here.snapshot()
            self.assertFalse(snapshot["available"])
            self.assertIn(words, snapshot["why"])
            self.assertEqual((await here.show(self.world, GLASS, WINDOW))["answer"], "refused")
        missing = Terminal(lambda payload: asyncio.sleep(0), environ={}, hypr=self.hypr, proc=self.proc,
                           which=lambda name: None if name == "foot" else "/usr/bin/" + name, platform="linux")
        self.assertIn("foot", missing.unavailable())
        self.assertEqual(self.hypr.calls, [])

    async def test_config_reload_sets_its_looks_again(self):
        await self.terminal.show(self.world, GLASS, WINDOW)
        before = len(self.hypr.dispatched())
        await self.terminal.event("configreloaded>>")
        again = self.hypr.dispatched()[before:]
        self.assertEqual(len(again), len(terminal.PROPS))
        self.assertTrue(all(text.startswith("hl.dsp.window.set_prop(") for text in again))


class PiecesTests(unittest.TestCase):
    def test_sessions_on_the_glass(self):
        listed = ('[{"name": "a", "cwd": "/home/me", "status": "idle", "startedAt": 1},'
                  ' {"name": "b", "cwd": "/home/me/hyprtown", "status": "waiting", "waitingFor": "permission prompt"},'
                  ' {"name": "c", "cwd": "/srv", "status": "busy"}, {"cwd": "/x", "status": "odd"}]')
        rows = sessions_from(listed, "/home/me")
        self.assertEqual([(row["name"], row["state"], row["folder"]) for row in rows],
                         [("b", "waiting", "~/hyprtown"), ("c", "working", "/srv"), ("a", "idle", "~"),
                          ("a session", "unknown", "/x")])
        self.assertEqual(rows[0]["waiting_for"], "permission prompt")
        with self.assertRaises(ValueError):
            sessions_from("not json", "/home/me")

    def test_command_line_and_lua(self):
        line = terminal_command("agora-terminal-1", "agora-1", Path("/home/me/agent agora"), Path("/rc"))
        self.assertTrue(line.startswith("foot --app-id=agora-terminal-1 "))
        self.assertIn("'--working-directory=/home/me/agent agora'", line)
        for option in ("status off", "extended-keys on", "'bash --rcfile /rc -i'"):
            self.assertIn(option, line)
        self.assertEqual(lua_string('a "b" \\ é'), '"a \\"b\\" \\\\ \\195\\169"')
        with self.assertRaises(ValueError):
            lua_string("one\ntwo")
        self.assertEqual(placement([10, 10, 900, 500], [1000, 520], {"at": [0, 0], "size": [2000, 1040]}),
                         (20, 20, 1800, 1000), "The game's pixels scaled to the desktop's (another scale).")
        with self.assertRaises(Refused):
            placement([10, 10, 900, 500], [1000, 520], {"at": [0, 0], "size": [200, 104]})

    def test_it_never_writes_into_the_terminal(self):
        """The review's line (§3): no keys, no paste, no focus from the server. The source names none of them, and the
        one way to Hyprland's dispatcher refuses everything but DISPATCHERS."""
        tree = ast.parse(inspect.getsource(terminal))
        for node in ast.walk(tree):  # the code itself: its docstrings say what it never does, in these words
            body = getattr(node, "body", None)
            if isinstance(body, list) and body and isinstance(body[0], ast.Expr) \
                    and isinstance(body[0].value, ast.Constant) and isinstance(body[0].value.value, str):
                body[0] = ast.Pass()
        source = ast.unparse(tree)
        for word in ("send-keys", "send_keys", "paste-buffer", "wtype", "ydotool", "xdotool", "hl.dsp.focus",
                     "send_shortcut", "send_key_state", "hl.dsp.pass", "sendshortcut", "load-buffer"):
            self.assertNotIn(word, source, word)
        self.assertEqual(DISPATCHERS, ("hl.dsp.window.move", "hl.dsp.window.resize", "hl.dsp.window.set_prop",
                                       "hl.dsp.window.alter_zorder"))
        hypr = FakeHypr()
        for refused in ("hl.dsp.focus", "hl.dsp.send_shortcut", "hl.dsp.exec_cmd"):
            with self.assertRaises(ValueError):
                asyncio.run(hypr.dispatch(refused, TERM, {}))
        with self.assertRaises(ValueError):
            asyncio.run(hypr.dispatch("hl.dsp.window.move", 'address:0x1" }) hl.exec_cmd("x', {}))
        self.assertEqual(hypr.calls, [])


if __name__ == "__main__":
    unittest.main()
