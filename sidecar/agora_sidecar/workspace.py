"""A private copy of the repository where one task's work happens, and the rules for touching it.

Builder's helpers read and write files only through this module. Every path is resolved inside
the task's git worktree and checked against fixed lists that live here, in code, not in the charter,
so no contractor can widen them:

- The helpers' tools may write text files under WRITABLE: all of the game's code (scripts/ and shaders/: the world's
  modules, its characters, runtime behaviors, the player, its movement and the interface; widened to all of the game's
  code and the physical world's logic in DECISIONS 169, after scripts/behaviors/ in DECISIONS 58), docs and preview scripts, except GAME_CODE_OFF_LIMITS:
  the parts of the game that show or decide permissions, approvals, Undo or the phone's pairing, its connection to the
  Agora server and the server's token, what starts the server or loads merged code into the running game, and what
  holds the owner's sign-ins; and the world's
  own Godot tests (writable_test(): a .gd file at the top of tests/, never the harness or a test of enforcement,
  which TESTS_OFF_LIMITS names; the owner widened it on 2026-10-09, DECISIONS 163, so a change they ask for can bring
  the test of the old behaviour with it). A change that edits or deletes an existing test assertion never merges on
  its own (automerge.test_changes): the owner reads what the test used to check and now checks, and decides.
- Code that runs in the user's own game once merged (RUNS_IN_GAME: every script under scripts/) may not add calls
  that run programs, reach the network, read or write files outside the project's resources, read the environment,
  reach classes by name or make code from text (DENIED_CODE), nor make the owner's decisions through the game's
  connection to the Agora server: approve, grant, undo, pair the phone, publish, answer for the owner, or change an
  agent's caps or models (DECIDING_CODE). A speed bump, not a sandbox: merged code runs unsandboxed, and a script
  determined to can hide a call, so these lines are a check on honest mistakes and plain attempts, not a proof.
  The same holds for what a change adds to the tests, which tools/run_tests.sh runs unsandboxed too, except the
  lines that keep a test offline (TEST_SETUP: AGORA_PORT 1).
- New buildings (DECISIONS 187): the tools may also write the Mason's Blender scripts
  (BLENDER_SCRIPTS, tools/blender/mason/<name>.py), which run only in the sandboxed Blender (blender.py), and the change
  may hold the models that run makes (MASON_ART, assets/nordic/mason/<name>.glb), each checked as data (glb_problems)
  and capped in size, here and on the committed range.
- The sandboxed bake may also change the BAKED scene files it generates.
- Nothing else may change: not data/ (charter, seed, personas), sidecar/ (the enforcement code and its
  tests), GAME_CODE_OFF_LIMITS, the tests beyond writable_test(), tools/ outside previews (tools/run_tests.sh with it),
  project.godot, scenes/ beyond the bake, or assets/ beyond MASON_ART, or tools/blender/ beyond BLENDER_SCRIPTS. Neither may anything whose path has a segment starting with ".git", a symlink or a nested repository.

The same rules are checked on the working copy before every check run and commit, and again on
the committed range when the user approves a merge, so code that ran inside the sandbox cannot
slip another file into the change.

At a commit the server, not the tools, gives each script or shader the change adds a Godot .uid
companion beside it (add_uids), as the editor would; the checks run Godot headless, which writes none.
It sits in the script's own folder, so it changes nothing about what a change may contain.

The Agora server itself is not sandboxed, so its tools never follow a link: every file is opened
one path segment at a time without following any (_open_inside), which also closes the gap
between checking a path and opening it while sandboxed code runs. Code that ran in the sandbox
may still leave links behind; new_links() finds them, and the task stops.
"""
from __future__ import annotations

import errno
import hashlib
import os
import re
import secrets
import shutil
import stat
import subprocess
from fnmatch import fnmatch
from pathlib import Path
from typing import Callable

from . import projects as projects_registry  # the owner's other repositories (DECISIONS 148, 172)
from .store import REPO_ROOT, agora_home

# All of the game's code, the physical world's logic included (DECISIONS 170; before it, the worlds' modules, costumes and behaviors, DECISIONS 58), docs and
# preview scripts, except GAME_CODE_OFF_LIMITS.
WRITABLE = ("scripts/", "shaders/", "docs/", "tools/previews/")
# Where merged code runs in the user's own game or bake, unsandboxed (previews run only inside the sandbox).
RUNS_IN_GAME = ("scripts/",)
# The parts of the game a task may never write (nor their .uid), by exact path: what shows or decides permissions,
# approvals, Undo or the phone's pairing; the game's connection to the Agora server and its token; what starts the
# server or loads merged code into the running game; what holds the owner's sign-ins or listens to them. The owner's
# line: "The only exceptions would be the parts that show or enforce permissions: the Approvals and Permissions pages,
# the server, and the security code." Compared without case (a case-blind disk opens the same file by either name).
GAME_CODE_OFF_LIMITS = frozenset({
    "scripts/sidecar_client.gd",          # the connection to the Agora server: reads its token, sends every decision
    "scripts/agora_server.gd",            # starts and restarts the Agora server (runs a program)
    "scripts/updates.gd",                 # loads merged code into the running game, and only after a merge
    "scripts/charter_levels.gd",          # what each trust level means, as the world says it
    "scripts/asks.gd",                    # what each agent may do, said from the charter's grants
    "scripts/ui/pages/approvals.gd",      # Approvals: the cards, Approve and Reject, Undo
    "scripts/ui/pages/permissions.gd",    # Permissions: levels, presets, budgets, and confirming a change
    "scripts/ui/pages/phone.gd",          # pairing the phone, and what it may decide
    "scripts/ui/pages/jobs.gd",           # Jobs: Stop, and Undo on a job's change
    "scripts/ui/pages/contractor.gd",     # an agent's page: what the charter lets it do, Undo, its standing triggers
    "scripts/ui/pages/builder.gd",        # the Mason's own engine and caps
    "scripts/ui/pages/genesis.gd",        # Genesis' caps and rounds
    "scripts/ui/pages/talk.gd",           # the caps on agents talking to each other
    "scripts/ui/pages/board.gd",          # the task board: the owner's posts, steers, extensions (spend) and stops
    "scripts/ui/chart_card.gd",           # a chart's marks: which values the server couldn't find in their records
    "scripts/ui/chart_plot.gd",           # the chart drawn from its record: the hollow, hatched † on a value not found
    "scripts/ui/pages/models.gd",         # which model each agent runs on (what it spends)
    "scripts/ui/pages/sec_contact.gd",    # the owner's contact email, which the reader sends to the SEC
    "scripts/ui/pages/github.gd",         # publishing to GitHub
    "scripts/ui/pages/mail.gd",           # the mail account's setup, and tidy-ups (archiving acts on its own)
    "scripts/ui/pages/server.gd",         # starting and restarting the Agora server, the API key's state
    "scripts/ui/pages/browser.gd",        # the owner's own browser: their sign-ins, kept apart from the agents'
    "scripts/browser/browser_engine.gd",  # the browser and its profiles (DECISIONS 123): the owner's sign-ins
    "scripts/browser/screens.gd",         # which profile each world screen shows
    "scripts/browser/world_screen.gd",    # a world screen in the owner's profile
    "scripts/browser/screen_use.gd",      # using a world screen: the owner's keys, clicks and clipboard
    "scripts/nordic/interiors/claude_code_screen.gd",  # when the owner's own terminal is asked over the glass (274)
    "scripts/browser/agent_screen.gd",    # the agents' profile: only the Agora server's pages
    "scripts/browser/lab_screen.gd",      # an agent screen's page (the Lab's dashboards)
    "scripts/voice/voice.gd",             # push-to-talk, and approving a job by a spoken yes
    "scripts/voice/mic.gd",               # the microphone, open only while the talk key is held
})
_OFF_LIMITS_FOLDED = frozenset(path.casefold() for path in GAME_CODE_OFF_LIMITS)
# The world's Godot tests a task may write (DECISIONS 163): a .gd file at the top of TESTS, never one TESTS_OFF_LIMITS names, never tests/fixtures/. The sidecar's own
# tests (sidecar/tests/) and tools/run_tests.sh stay out of reach with the rest of sidecar/ and tools/.
TESTS = "tests/"
TESTS_OFF_LIMITS = frozenset({
    "tests/wait.gd",                 # the harness every test waits with
    "tests/permissions_test.gd",     # the Permissions tab: the charter's levels and what changing one asks
    "tests/pages_test.gd",           # Approvals: the cards, what a decision sends, what merging applies
    "tests/conversation_test.gd",    # end to end through the Agora server: approvals, tasks and their merges
    "tests/reload_test.gd",          # what loads into the running game, and only after a merge
    "tests/browser_test.gd",         # the browser's profiles kept apart (DECISIONS 123)
    "tests/world_browser_test.gd",   # the same, on the world's screens
    "tests/agent_screens_test.gd",   # the agents' profile shows only the Agora server's pages
})
# What a line added to a test may do that DENIED_CODE would otherwise refuse: keep the test offline, as every test does.
TEST_SETUP = re.compile(r"\bOS\s*\.\s*set_environment\s*\(\s*\"AGORA_PORT\"\s*,\s*\"1\"\s*\)")
# Calls a line added there may not make: programs (or a restart with other arguments), the network, files beyond the
# project's own resources (checking that one exists, reading res:// text or loading a res:// resource is fine), the
# environment (which can hold keys), classes or singletons reached by name or held in a variable, code made from text,
# the project's settings, and the owner's microphone, camera, clipboard or screen. Matched on the whole line, comments
# included.
DENIED_CODE = re.compile(
    r"\bOS\s*\.\s*(?:execute|execute_with_pipe|create_process|create_instance|shell_open|shell_show_in_file_manager|"
    r"open_with_program|kill|set_environment|get_environment|has_environment|unset_environment|move_to_trash|"
    r"request_permissions?|set_restart_on_exit|call|callv|call_deferred|get|set)\b"
    r"|\bFileAccess\s*\.\s*(?!file_exists\b|get_file_as_string\s*\(\s*[\"']res://)\w+"
    r"|\b(?:DirAccess|HTTP\w*|StreamPeerTCP|StreamPeerTLS|StreamPeerUDS|TCPServer|UDPServer|UDSServer|PacketPeerUDP|"
    r"PacketPeerDTLS|DTLSServer|WebSocket\w*|WebRTC\w*|ENet\w*|SceneMultiplayer|MultiplayerPeerExtension|"
    r"JavaScriptBridge|ClassDB|Expression|ResourceSaver|GDExtensionManager|EditorInterface|Thread|IP|"
    r"AudioStreamMicrophone|AudioEffectRecord|CameraServer|CameraFeed)\b"
    r"|\bGDScript\s*\.\s*new\b|\bsource_code\b"
    r"|\bEngine\s*\.\s*get_singleton\b"
    r"|\bProjectSettings\s*\.\s*(?:set_setting|set|save|save_custom|load_resource_pack)\b"
    # A singleton held in a variable or passed along, to call what the lines above refuse under another name.
    r"|(?<![\"'\w])(?:OS|FileAccess|ProjectSettings|Engine|ResourceLoader)\b(?!\s*\.)(?![\"'])"
    r"|\b(?:pre)?load\s*\(\s*[\"'](?!res://)"
    r"|\.\s*load(?:_threaded_request)?\s*\(\s*(?![\"']res://)"
    r"|\.\s*save\s*\(\s*[^\s)]|\bsave_(?:png|jpg|webp|exr)\s*\(|\bload_from_file\b"
    # Objects made from text: what ClassDB.instantiate does, under other names. JSON.to_native and
    # Marshalls.base64_to_variant (with their allow_objects) build any class from a name made from parts, a
    # StreamPeerUDS among them (DECISIONS 272).
    r"|\b(?:str_to_var|bytes_to_var_with_objects|dict_to_inst|to_native|base64_to_variant)\b"
    r"|\bclipboard_get\w*|\bscreen_get_image\w*"
    r"|user://")
# What code that runs in the game may not add on top of that: the owner's decisions, made through the game's connection
# to the Agora server (scripts/sidecar_client.gd), whose methods and message types these name. A world module that
# approved, granted, undid, paired, published, answered for the owner or changed an agent's caps or models would take
# the owner's place. Tokens.resolve (a colour) and NordicViews.resolve (a camera) are not decisions. Not checked in the
# tests, which talk only to their own throwaway server and read what would have been sent.
DECIDING_CODE = re.compile(
    r"\b(?!Tokens\b|NordicViews\b)\w+\s*\.\s*resolve\s*\("
    r"|[\"']resolve[\"']"
    r"|\b(?:undo_change|permissions_(?:preview|confirm|cancel)|phone_action|answer_question|builder_settings|"
    r"genesis_settings|models_settings|talk_settings|rounds_settings|round_now|repo_action|restart_when_idle|"
    r"save_mail_address|propose_tidy|foia_track|save_sec_contact|trigger_action|stop_job|cancel_watch|cancel_run|"
    r"read_token|auth_sent|send_text|board_(?:post|say|steer|extend|stop)|"
    # The owner's own terminal over the Workshop's glass (terminal.py, DECISIONS 274): only the glass's
    # script asks for it, when the owner has framed the glass; nothing else in the game may put it in front of them.
    r"terminal_action|ask_for_terminal|wants_terminal)\b"
    # The same requests written out as the messages those methods send.
    r"|[\"']type[\"']\s*(?::|\]\s*=)\s*[\"'](?:resolve|undo_change|permissions|phone|repo|restart|answer|forget|"
    r"mail_setup|mail_propose|foia_track|triggers|watches|jobs|genesis|models|builder|talk|sec_contact|board|terminal)[\"']"
    r"|sidecar\.token")
BAKED = ("scenes/nordic_atmosphere.tres",)
# The Mason's buildings (wide Blender access for low-friction building, made safe by the sandbox; DECISIONS 187).
# Two folders of its own, flat, by name:
# - BLENDER_SCRIPTS: the Blender Python scripts that model its buildings (tools/blender/mason/<name>.py), written by the
#   tools like any text. Blender Python is arbitrary code, so these run only in the sandbox (blender.py, sandbox_linux
#   blender_command): never by tools/blender/build.sh or anyone by hand. The kit they
#   import (tools/blender/nordic_kit.py, mason_parts.py, mason_build.py) stays the owner's: a task can't write it, so
#   nothing the owner runs outside the sandbox ever imports a task's Python.
# - MASON_ART: the .glb each script makes (assets/nordic/mason/<name>.glb), written only by that sandboxed Blender run
#   (never by the tools, which write text), checked as data (glb_problems: a well-formed binary glTF that names no file
#   outside itself) and capped in size (MAX_ART_BYTES a file, MAX_ART_CHANGE a change). The folder holds a .gdignore, so
#   Godot's editor never imports it (no .import file, no import script): the bake reads each file with GLTFDocument
#   (scripts/nordic/buildings.gd) and saves the building into the baked world as plain meshes.
BLENDER_SCRIPTS = "tools/blender/mason/"
MASON_ART = "assets/nordic/mason/"
_NAME = r"[a-z][a-z0-9_]{0,47}"
MAX_ART_BYTES = 8_000_000
MAX_ART_CHANGE = 24_000_000
READABLE_SUFFIXES = {".gd", ".gdshader", ".gdshaderinc", ".md", ".txt", ".json", ".tres", ".tscn", ".uid",
                     ".cfg", ".sh", ".py", ".toml", ".yml", ".yaml", ".csv", ".godot", ".gitignore"}
WRITABLE_SUFFIXES = {".gd", ".gdshader", ".gdshaderinc", ".md", ".txt"}
NOT_LISTED = (".godot/", "assets/external/")
MAX_WRITE_BYTES = 200_000
MAX_READ_BYTES = 400_000
READ_LINES = 400
LIST_LIMIT = 400
SEARCH_LIMIT = 80
AUTHOR = ("Mason (Hyprtown)", "builder@hyprtown.invalid")
# Godot 4.4+ keeps the UID of each script and shader in a companion "<file>.uid": one line, "uid://" and a random
# 63-bit number in base 34, digits a-y for 0-24 then 0-8 for 25-33 (ResourceUID::id_to_text). Its editor writes one
# the first time it sees such a file without; Godot run headless writes none. The model writes only the text of a
# file, and its tools cannot write .uid files: the server writes them at a commit (add_uids).
UID_SUFFIXES = (".gd", ".gdshader", ".gdshaderinc")
UID_DIGITS = "abcdefghijklmnopqrstuvwxy012345678"
GIT = ["git", "-c", "core.hooksPath=/dev/null", "-c", "core.fsmonitor=false", "-c", "core.symlinks=true",
       "-c", "commit.gpgsign=false"]


class PolicyError(ValueError):
    """A request the workspace refuses. The message is shown to the model or the user."""


class MergeBlocked(PolicyError):
    """Something the user can fix before approving again, such as uncommitted changes."""


class MergeConflict(PolicyError):
    """The owner's branch moved on (another run's change went in, DECISIONS 169) and this change no longer merges
    cleanly: nothing was merged and the change stays on its branch. A job's run that ends here goes again from the branch
    as it is now (jobs.py), rather than waiting for the owner as MergeBlocked does."""


class CarryFailed(PolicyError):
    """Saved work that no longer applies to the user's branch; it stays where it was."""


class LinkMade(Exception):
    """Code that ran in the sandbox left a link in the private copy. Not a PolicyError: the model is not told
    and asked to try again; the task stops."""


def repo_root() -> Path:
    configured = os.environ.get("AGORA_REPO")
    return Path(configured).resolve() if configured else REPO_ROOT


def _env() -> dict:
    return {**os.environ, "GIT_TERMINAL_PROMPT": "0", "GIT_OPTIONAL_LOCKS": "0"}


def git(cwd: Path, *args: str, check: bool = True, raw: bool = False) -> str:
    """git with hooks and fsmonitor off: the sidecar runs git over files a model wrote.
    `raw` keeps the output exactly as printed (porcelain formats start with significant spaces)."""
    result = subprocess.run([*GIT, *args], cwd=cwd, capture_output=True, text=True, env=_env())
    if check and result.returncode != 0:
        raise subprocess.CalledProcessError(result.returncode, args, result.stdout, result.stderr)
    if raw:
        return result.stdout
    return result.stdout.strip() if check else result.stdout.strip() + result.stderr.strip()


def parse_numstat(numbers: str) -> dict:
    files, added, removed = [], 0, 0
    for line in numbers.splitlines():
        plus, minus, path = line.split("\t", 2)
        files.append(path)
        if plus != "-":
            added += int(plus)
            removed += int(minus)
    return {"files": files, "added": added, "removed": removed}


def range_stat(repo: Path, base: str, head: str) -> dict:
    return parse_numstat(git(repo, "diff", "--numstat", "--no-renames", base, head))


def normalise(path: object) -> str:
    """A repository-relative path, or PolicyError. Never touches the filesystem."""
    if not isinstance(path, str) or not path.strip() or "\x00" in path or len(path) > 300:
        raise PolicyError("Give a path relative to the repository root, e.g. scripts/nordic/boardwalks.gd.")
    text = path.strip().replace("\\", "/")
    if text.startswith(("/", "~")) or re.match(r"^[A-Za-z]:", text):
        raise PolicyError("Use a path relative to the repository root, e.g. scripts/nordic/boardwalks.gd.")
    parts = [part for part in text.split("/") if part not in ("", ".")]
    if any(part == ".." for part in parts):
        raise PolicyError("Paths may not contain '..'.")
    if any(part.startswith(".git") for part in parts):
        raise PolicyError("Git's own files are off limits.")
    return "/".join(parts)


def writable_test(relative: str) -> bool:
    """A Godot test a task may write: tests/<name>.gd, not one TESTS_OFF_LIMITS names."""
    name = relative[len(TESTS):] if relative.startswith(TESTS) else ""
    return name.endswith(".gd") and "/" not in name and not name.startswith(".") and relative not in TESTS_OFF_LIMITS


def game_code_off_limits(relative: str) -> bool:
    """One of GAME_CODE_OFF_LIMITS, or its .uid, whatever the case of its letters."""
    return relative.removesuffix(".uid").casefold() in _OFF_LIMITS_FOLDED


def blender_script(relative: str) -> bool:
    """One of the Mason's Blender scripts: tools/blender/mason/<name>.py, flat, lower-case (DECISIONS 187)."""
    return relative.startswith(BLENDER_SCRIPTS) and re.fullmatch(_NAME + r"\.py", relative[len(BLENDER_SCRIPTS):]) is not None


def mason_art(relative: str) -> bool:
    """One of the models the sandboxed Blender makes from them: assets/nordic/mason/<name>.glb, flat, lower-case."""
    return relative.startswith(MASON_ART) and re.fullmatch(_NAME + r"\.glb", relative[len(MASON_ART):]) is not None


def may_write(relative: str) -> bool:
    if game_code_off_limits(relative):
        return False
    return ((relative.startswith(WRITABLE) and Path(relative).suffix in WRITABLE_SUFFIXES) or writable_test(relative)
            or blender_script(relative))


def may_change(relative: str) -> bool:
    """What a finished change may contain: tool writes, Godot's .uid companions, the bake, and the Mason's models (made
    by the sandboxed Blender, never by the tools)."""
    if relative in BAKED:
        return True
    parts = relative.split("/")
    if any(part.startswith(".git") or part in ("", ".", "..") for part in parts):
        return False
    if game_code_off_limits(relative):
        return False
    if writable_test(relative) or (relative.endswith(".gd.uid") and writable_test(relative[:-4])):
        return True
    if blender_script(relative) or mason_art(relative):
        return True
    return relative.startswith(WRITABLE) and (Path(relative).suffix in WRITABLE_SUFFIXES or relative.endswith(".uid"))


GLB_MAGIC = b"glTF"
_JSON_CHUNK = 0x4E4F534A
_BIN_CHUNK = 0x004E4942


def glb_problems(data: bytes) -> list[str]:
    """What is wrong with a model as data, in plain words ([] when nothing): it must be one binary glTF 2.0 file whose
    header and chunks add up, whose JSON parses, and whose buffers and images all live inside it (no `uri`: a model
    may not name another file, on the disk or the network, for whatever loads it to read)."""
    import json
    import struct
    if len(data) > MAX_ART_BYTES:
        return [f"it is {len(data)} bytes, over the {MAX_ART_BYTES} a model may be"]
    if len(data) < 20 or data[:4] != GLB_MAGIC:
        return ["it is not a binary glTF (.glb) file"]
    _, version, length = struct.unpack_from("<4sII", data, 0)
    if version != 2 or length != len(data):
        return ["its glTF header is wrong (version 2, and the file's own length)"]
    offset, chunks = 12, []
    while offset < len(data):
        if offset + 8 > len(data):
            return ["a chunk of it runs past the end of the file"]
        size, kind = struct.unpack_from("<II", data, offset)
        if offset + 8 + size > len(data):
            return ["a chunk of it runs past the end of the file"]
        chunks.append((kind, data[offset + 8: offset + 8 + size]))
        offset += 8 + size
    if not chunks or chunks[0][0] != _JSON_CHUNK or any(kind not in (_JSON_CHUNK, _BIN_CHUNK) for kind, _ in chunks) \
            or len(chunks) > 2:
        return ["its chunks are not one JSON chunk and at most one binary chunk"]
    try:
        document = json.loads(chunks[0][1].decode("utf-8"))
    except (UnicodeDecodeError, ValueError):
        return ["its JSON chunk does not parse"]
    if not isinstance(document, dict) or not str((document.get("asset") or {}).get("version", "")).startswith("2."):
        return ["it is not glTF 2.0"]
    problems = []
    for kind in ("buffers", "images"):
        for index, item in enumerate(document.get(kind) or []):
            if isinstance(item, dict) and "uri" in item:
                problems.append(f"its {kind[:-1]} {index} names another file ({str(item['uri'])[:60]!r}); everything a "
                                "model holds must be inside it")
    return problems


def runs_in_game(relative: str) -> bool:
    """Code the owner's game runs once merged, unsandboxed: any script under scripts/ (DECISIONS 170)."""
    return relative.startswith(RUNS_IN_GAME) and relative.endswith(".gd")


# Where DENIED_CODE is checked: code that runs in the game, and the tests a task may write (tools/run_tests.sh runs them
# unsandboxed once merged).
CHECKED_CODE = (*RUNS_IN_GAME, TESTS)


def checked_code(relative: str) -> bool:
    return runs_in_game(relative) or writable_test(relative)


def uid_text(number: int) -> str:
    """A Godot resource UID as text, as ResourceUID::id_to_text writes it: base 34, most significant digit first."""
    digits = ""
    while True:
        number, digit = divmod(number, len(UID_DIGITS))
        digits = UID_DIGITS[digit] + digits
        if not number:
            return "uid://" + digits


def new_uid() -> str:
    """A fresh UID, random like Godot's own (ResourceUID::create_id): 63 random bits, never negative."""
    return uid_text(secrets.randbits(63))


def denied_in(relative: str, lines: list[str]) -> list[str]:
    """Each call from DENIED_CODE (and, in game code, DECIDING_CODE) that `lines` (added to `relative`) make, once, in
    the commit rules' words."""
    found: list[str] = []
    deciding: list[str] = []
    test = relative.startswith(TESTS)
    for line in lines:
        for match in DENIED_CODE.finditer(TEST_SETUP.sub("", line) if test else line):
            name = re.sub(r"\s+", "", match.group(0)).rstrip("(\"'")
            if name not in found:
                found.append(name)
        for match in () if test else DECIDING_CODE.finditer(line):
            name = re.sub(r"\s+", "", match.group(0)).rstrip("(")
            if name not in deciding:
                deciding.append(name)
    where = "code that runs in the game or its tests" if test else "code that runs in the game"
    return [f"{relative} adds {name} ({where} may not run programs, reach the network, read "
            "files or the environment, or reach classes by name)" for name in found] + \
        [f"{relative} adds {name} (code that runs in the game may not make the owner's decisions: approve, grant, "
         "undo, pair the phone, publish, answer for them, or change an agent's caps or models)" for name in deciding]


def added_lines(diff: str) -> dict[str, list[str]]:
    """The lines a unified diff adds, by path (b/ side). Deleted files add nothing."""
    added: dict[str, list[str]] = {}
    path = None
    for line in diff.splitlines():
        if line.startswith("+++ "):
            target = line[4:]
            path = target[2:] if target.startswith("b/") else None
        elif path and line.startswith("+"):
            added.setdefault(path, []).append(line[1:])
    return added


DIFF_ADDED = ("diff", "--unified=0", "--no-renames", "--no-color", "--no-ext-diff", "--no-textconv")


def check_range(repo: Path, base: str, head: str) -> list[str]:
    """Problems with the committed change base..head: paths outside the rules, links, submodules, and calls code
    that runs in the game may not add."""
    raw = git(repo, "diff", "--raw", "-z", "--no-renames", "--no-abbrev", base, head, raw=True)
    fields = raw.split("\0")
    problems = []
    index = 0
    while index + 1 < len(fields):
        meta, path = fields[index], fields[index + 1]
        index += 2
        if not meta.startswith(":"):
            continue
        new_mode = meta[1:].split(" ")[1]
        if new_mode in ("120000", "160000"):
            problems.append(f"{path} (a link or nested repository)")
        elif not may_change(path):
            problems.append(path)
    added = added_lines(git(repo, *DIFF_ADDED, base, head, "--", *CHECKED_CODE, raw=True))
    for path, lines in added.items():
        if checked_code(path):
            problems += denied_in(path, lines)
    problems += art_problems_in_range(repo, fields)
    return problems


def art_problems_in_range(repo: Path, fields: list[str]) -> list[str]:
    """The Mason's models a committed change adds or changes (from `git diff --raw -z`'s fields), each read from git's
    own store and checked as data (glb_problems), and their sizes together under MAX_ART_CHANGE."""
    problems, total = [], 0
    for index in range(0, len(fields) - 1, 2):
        meta, path = fields[index], fields[index + 1]
        if not meta.startswith(":") or not mason_art(path):
            continue
        parts = meta[1:].split(" ")
        if len(parts) < 4 or set(parts[3]) == {"0"}:  # deleted: nothing to check
            continue
        data = subprocess.run([*GIT, "cat-file", "blob", parts[3]], cwd=repo, capture_output=True, env=_env(),
                              check=True).stdout
        total += len(data)
        problems += [f"{path} ({problem})" for problem in glb_problems(data)]
    if total > MAX_ART_CHANGE:
        problems.append(f"the change's models come to {total} bytes, over the {MAX_ART_CHANGE} one change may add")
    return problems


def _through_a_link(relative: str) -> str:
    return f"{relative} goes through a link; only plain files inside the repository are allowed."


def _refused(relative: str, folder: int, name: str, error: OSError) -> Exception:
    """Why opening `name` in the open folder failed, in the tools' words. (macOS reports a link met on the
    way as "not a folder", so the entry itself is asked.)"""
    try:
        if stat.S_ISLNK(os.stat(name, dir_fd=folder, follow_symlinks=False).st_mode):
            return PolicyError(_through_a_link(relative))
    except OSError:
        pass
    if error.errno == errno.ELOOP:
        return PolicyError(_through_a_link(relative))
    if error.errno == errno.ENOTDIR:
        return PolicyError(f"No such file: {relative}")
    if error.errno == errno.EISDIR:
        return PolicyError(f"{relative} is a folder, not a file.")
    return error


class Workspace:
    """One task's git worktree on its own branch, outside the repository and outside Godot's view."""

    def __init__(self, repo: Path, root: Path, gitdir: Path, branch: str, base: str, started_on: str = ""):
        self.repo = repo
        self.root = root
        self.real_root = Path(os.path.realpath(root))
        self.gitdir = gitdir
        self.branch = branch
        self.base = base
        self.started_on = started_on  # the user's branch the task started from ("" if HEAD was detached)
        self.initial_links: set[tuple[str, str]] = set()

    # ---- lifecycle ---------------------------------------------------------------------

    @classmethod
    def create(cls, run_id: str, repo: Path | None = None) -> "Workspace":
        repo = repo or repo_root()
        if not re.match(r"^run_[a-z0-9]+$", run_id):
            raise ValueError(f"invalid run id {run_id!r}")
        base = git(repo, "rev-parse", "--verify", "HEAD^{commit}")
        started_on = current_branch(repo)
        branch = "builder/" + run_id.replace("_", "-")
        root = agora_home() / "worktrees" / run_id
        root.parent.mkdir(parents=True, exist_ok=True)
        git(repo, "worktree", "add", "--quiet", "-b", branch, str(root), base)
        # Read once, now, while only we have written there; later git calls never trust root/.git.
        gitdir = Path(git(root, "rev-parse", "--absolute-git-dir"))
        workspace = cls(repo, root, gitdir, branch, base, started_on)
        workspace._clone_untracked()
        # Whatever links the user's own files bring; any other link was made by the task's code.
        workspace.initial_links = workspace.links()
        return workspace

    def _clone_untracked(self) -> None:
        clone_untracked(self.repo, self.root)

    def remove(self, delete_branch: bool) -> None:
        git(self.repo, "worktree", "remove", "--force", str(self.root), check=False)
        if self.root.exists():  # git refuses some trees (e.g. a stale lock); the folder is ours to delete
            shutil.rmtree(self.root, ignore_errors=True)
        git(self.repo, "worktree", "prune", check=False)
        if delete_branch:
            git(self.repo, "branch", "-D", self.branch, check=False)

    def _git(self, *args: str, check: bool = True, raw: bool = False) -> str:
        return git(self.root, f"--git-dir={self.gitdir}", f"--work-tree={self.root}", *args, check=check, raw=raw)

    # ---- paths -------------------------------------------------------------------------

    def resolve(self, path: object) -> tuple[str, Path]:
        relative = normalise(path)
        target = self.root / relative
        # Refuse any path that leaves the worktree through a symlink, at any depth.
        if os.path.realpath(target) != os.path.join(self.real_root, relative):
            raise PolicyError(_through_a_link(relative))
        return relative, target

    def _open_inside(self, relative: str, flags: int, make_folders: bool = False) -> int:
        """Open root/relative one segment at a time without following a link anywhere, and return the
        descriptor. A link made after resolve() looked, by code running in the sandbox, is refused too."""
        parts = relative.split("/")
        folder = os.open(self.real_root, os.O_RDONLY | os.O_DIRECTORY | os.O_CLOEXEC)
        try:
            for part in parts[:-1]:
                inner_flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC
                try:
                    inner = os.open(part, inner_flags, dir_fd=folder)
                except FileNotFoundError:
                    if not make_folders:
                        raise
                    os.mkdir(part, 0o755, dir_fd=folder)
                    inner = os.open(part, inner_flags, dir_fd=folder)
                except OSError as error:
                    raise _refused(relative, folder, part, error) from None
                os.close(folder)
                folder = inner
            try:
                return os.open(parts[-1], flags | os.O_NOFOLLOW | os.O_CLOEXEC, 0o644, dir_fd=folder)
            except FileNotFoundError:
                raise
            except OSError as error:
                raise _refused(relative, folder, parts[-1], error) from None
        finally:
            os.close(folder)

    def _read_bytes(self, relative: str) -> bytes:
        """A plain file's bytes, reached without following any link."""
        try:
            fd = self._open_inside(relative, os.O_RDONLY | os.O_NONBLOCK)
        except FileNotFoundError:
            raise PolicyError(f"No such file: {relative}") from None
        with os.fdopen(fd, "rb") as handle:
            info = os.fstat(handle.fileno())
            if not stat.S_ISREG(info.st_mode):
                raise PolicyError(f"No such file: {relative}")
            if info.st_nlink != 1:
                raise PolicyError(f"{relative} is linked to another file; only plain files can be read.")
            if info.st_size > MAX_READ_BYTES:
                raise PolicyError(f"{relative} is too large to read ({info.st_size} bytes).")
            return handle.read(MAX_READ_BYTES + 1)

    def _write_bytes(self, relative: str, data: bytes) -> None:
        """Create or replace a plain file, reached without following any link. It is emptied only once it is
        known to be a plain file with no other name, so nothing outside the copy can be changed through it."""
        fd = self._open_inside(relative, os.O_WRONLY | os.O_CREAT | os.O_NONBLOCK, make_folders=True)
        with os.fdopen(fd, "wb") as handle:
            info = os.fstat(handle.fileno())
            if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
                raise PolicyError(f"{relative} is not a plain file; only plain files inside the repository can be written.")
            handle.truncate(0)
            handle.write(data)

    def _create_bytes(self, relative: str, data: bytes) -> bool:
        """Create a plain file where nothing has the name yet, reached without following any link. False, and
        nothing written, if a file or folder already has the name or its folder is gone; a link is refused, as
        everywhere (PolicyError)."""
        try:
            fd = self._open_inside(relative, os.O_WRONLY | os.O_CREAT | os.O_EXCL)
        except (FileExistsError, FileNotFoundError):
            return False
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
        return True

    def base_text(self, relative: str, limit: int = 16000) -> str:
        """A file as it is in the task's base commit, from git's own store: never read through the worktree,
        where code that ran in the sandbox could have left a link."""
        try:
            return self._git("show", f"{self.base}:{relative}", raw=True)[:limit]
        except subprocess.CalledProcessError:
            return "(missing)"

    def links(self) -> set[tuple[str, str]]:
        """Every symbolic link in the copy, as (path, where it points). Nothing here follows one."""
        found = set()
        for folder, folders, files in os.walk(self.real_root):
            for name in folders + files:
                path = os.path.join(folder, name)
                if os.path.islink(path):
                    try:
                        points_to = os.readlink(path)
                    except OSError:
                        points_to = "?"
                    found.add((os.path.relpath(path, self.real_root), points_to))
        return found

    def new_links(self) -> list[str]:
        """Links that were not there when the copy was made, as 'path -> where it points'."""
        made = sorted(self.links() - self.initial_links)
        return [f"{path} -> {' '.join(points_to.split())[:160]}" for path, points_to in made]

    # ---- tools -------------------------------------------------------------------------

    def list_files(self, path: object = ".", pattern: object = "") -> str:
        prefix = "" if path in (".", "", None) else normalise(path).rstrip("/") + "/"
        if not isinstance(pattern, str):
            raise PolicyError("pattern must be text")
        tracked = self._git("ls-files", "-z", "--cached", "--others", "--exclude-standard", raw=True).split("\0")
        files = sorted({f for f in tracked if f and f.startswith(prefix) and not f.startswith(NOT_LISTED)
                        and (self.root / f).exists()})
        if pattern:
            try:
                matcher = re.compile(pattern)
            except re.error as error:
                raise PolicyError(f"Invalid pattern: {error}") from None
            files = [f for f in files if matcher.search(f)]
        if not files:
            return f"No files under {prefix or 'the repository root'}" + (f" matching {pattern!r}." if pattern else ".")
        shown = files[:LIST_LIMIT]
        more = f"\n… and {len(files) - LIST_LIMIT} more; narrow the path." if len(files) > LIST_LIMIT else ""
        return "\n".join(shown) + more

    def read(self, path: object, offset: object = 1, limit: object = READ_LINES) -> str:
        relative, target = self.resolve(path)
        if target.suffix not in READABLE_SUFFIXES:
            raise PolicyError(f"{relative} is not a text file this tool reads.")
        data = self._read_bytes(relative)
        if not isinstance(offset, int) or isinstance(offset, bool) or offset < 1:
            offset = 1
        if not isinstance(limit, int) or isinstance(limit, bool) or not 1 <= limit <= 2000:
            limit = READ_LINES
        lines = data.decode("utf-8", errors="replace").splitlines()
        chunk = lines[offset - 1: offset - 1 + limit]
        body = "\n".join(f"{number:5d}\t{line}" for number, line in enumerate(chunk, offset))
        tail = ""
        if offset - 1 + limit < len(lines):
            tail = f"\n… {len(lines) - (offset - 1 + limit)} more lines; read again with offset={offset + limit}."
        return f"{relative} ({len(lines)} lines)\n{body}{tail}" if chunk else f"{relative} is empty or has fewer lines."

    def search(self, pattern: object, path: object = ".") -> str:
        if not isinstance(pattern, str) or not pattern or len(pattern) > 200:
            raise PolicyError("pattern must be a regular expression of up to 200 characters")
        try:
            matcher = re.compile(pattern)
        except re.error as error:
            raise PolicyError(f"Invalid pattern: {error}") from None
        listing = self.list_files(path)
        hits, skipped = [], []
        for relative in listing.splitlines():
            if Path(relative).suffix not in READABLE_SUFFIXES:
                continue
            try:
                # Refused, not followed: a link, or a path through one, may lead anywhere on the computer.
                self.resolve(relative)
                data = self._read_bytes(relative)
            except PolicyError as error:
                if "link" in str(error):
                    skipped.append(relative)
                continue
            for number, line in enumerate(data.decode("utf-8", errors="replace").splitlines(), 1):
                if matcher.search(line):
                    hits.append(f"{relative}:{number}: {line.strip()[:200]}")
                    if len(hits) >= SEARCH_LIMIT:
                        return "\n".join(hits) + f"\n… stopped at {SEARCH_LIMIT} matches; narrow the search."
        note = (f"\n(Not searched, because they are links: {', '.join(skipped[:10])}"
                f"{' and more' if len(skipped) > 10 else ''}.)" if skipped else "")
        return ("\n".join(hits) if hits else f"No matches for {pattern!r}.") + note

    def write(self, path: object, content: object) -> str:
        relative, target = self.resolve(path)
        self._check_writable(relative)
        if not isinstance(content, str):
            raise PolicyError("content must be text")
        data = content.encode("utf-8")
        if len(data) > MAX_WRITE_BYTES:
            raise PolicyError(f"Files are limited to {MAX_WRITE_BYTES} bytes.")
        existed = os.path.lexists(target)
        self._write_bytes(relative, data)
        return f"{'Replaced' if existed else 'Created'} {relative} ({content.count(chr(10)) + 1} lines)."

    def edit(self, path: object, old: object, new: object, replace_all: object = False) -> str:
        relative, target = self.resolve(path)
        self._check_writable(relative)
        if not isinstance(old, str) or not isinstance(new, str) or not old:
            raise PolicyError("old_text and new_text must be text, and old_text may not be empty")
        if old == new:
            raise PolicyError("old_text and new_text are identical")
        try:
            text = self._read_bytes(relative).decode("utf-8")
        except PolicyError as error:
            if str(error).startswith("No such file"):
                raise PolicyError(f"No such file: {relative}. Use write_file to create it.") from None
            raise
        except UnicodeDecodeError:
            raise PolicyError(f"{relative} is not UTF-8 text; replace it with write_file.") from None
        count = text.count(old)
        if count == 0:
            raise PolicyError(f"old_text was not found in {relative}. Read the file again and copy the text exactly.")
        if count > 1 and replace_all is not True:
            raise PolicyError(f"old_text occurs {count} times in {relative}; include more context or set replace_all.")
        updated = text.replace(old, new) if replace_all is True else text.replace(old, new, 1)
        data = updated.encode("utf-8")
        if len(data) > MAX_WRITE_BYTES:
            raise PolicyError(f"Files are limited to {MAX_WRITE_BYTES} bytes.")
        self._write_bytes(relative, data)
        return f"Edited {relative} ({count if replace_all is True else 1} replacement{'s' if replace_all is True and count > 1 else ''})."

    @staticmethod
    def _check_writable(relative: str) -> None:
        if game_code_off_limits(relative):
            raise PolicyError(f"Not permitted: {relative}. Tasks may change the game's code, but never the parts that "
                              "show or decide permissions, approvals, Undo or the phone's pairing, the connection to "
                              "the Hyprtown server, what starts it or loads merged code, or the owner's browser and "
                              "microphone: " + ", ".join(sorted(GAME_CODE_OFF_LIMITS)) + ".")
        if not may_write(relative):
            places = ", ".join(WRITABLE)
            raise PolicyError(f"Not permitted: {relative}. Tasks may only write .gd, .gdshader, .md or .txt files "
                              f"under {places}, the world's Godot tests (tests/*.gd), and Blender scripts for new "
                              f"buildings as {BLENDER_SCRIPTS}<name>.py (lower-case, no subfolders; their models in "
                              f"{MASON_ART} are made by the sandboxed Blender build, not written). The charter, the Hyprtown "
                              "server, "
                              "tools/run_tests.sh, project settings, the test harness and the tests of enforcement ("
                              + ", ".join(sorted(TESTS_OFF_LIMITS)) + ") are off limits.")

    # ---- the change --------------------------------------------------------------------

    def changes(self) -> list[str]:
        """Every path that differs from the base: modified, added, deleted or untracked."""
        raw = self._git("status", "--porcelain=v1", "-z", "--untracked-files=all", "--no-renames", raw=True)
        paths = []
        for entry in raw.split("\0"):
            if len(entry) > 3:
                paths.append(entry[3:])
        return sorted(set(paths))

    def violations(self) -> list[str]:
        problems = []
        for relative in self.changes():
            target = self.root / relative
            if target.is_symlink():
                problems.append(f"{relative} (a link)")
            elif target.is_dir() and (target / ".git").exists():
                problems.append(f"{relative} (a nested repository)")
            elif not may_change(relative.rstrip("/")):
                problems.append(relative)
        problems += self.art_problems()
        # What the change adds to code that runs in the game: tracked files against the base, new ones whole.
        for path, lines in added_lines(self._git(*DIFF_ADDED, self.base, "--", *CHECKED_CODE, raw=True)).items():
            if checked_code(path):
                problems += denied_in(path, lines)
        untracked = self._git("ls-files", "--others", "--exclude-standard", "-z", "--", *CHECKED_CODE, raw=True)
        for relative in filter(None, untracked.split("\0")):
            target = self.root / relative
            if checked_code(relative) and target.is_file() and not target.is_symlink():
                problems += denied_in(relative, target.read_text(encoding="utf-8", errors="replace").splitlines())
        return problems

    def art_problems(self) -> list[str]:
        """The Mason's models in the copy that differ from the base, each checked as data (glb_problems) and their
        sizes together under MAX_ART_CHANGE. Read without following a link (a link is refused anyway)."""
        problems, total = [], 0
        for relative in self.changes():
            if not mason_art(relative) or not os.path.lexists(self.root / relative):
                continue
            try:
                fd = self._open_inside(relative, os.O_RDONLY | os.O_NONBLOCK)
            except (OSError, PolicyError):
                problems.append(f"{relative} (could not be read as a plain file)")
                continue
            with os.fdopen(fd, "rb") as handle:
                if not stat.S_ISREG(os.fstat(handle.fileno()).st_mode):
                    problems.append(f"{relative} (not a plain file)")
                    continue
                data = handle.read(MAX_ART_BYTES + 1)
            total += len(data)
            problems += [f"{relative} ({problem})" for problem in glb_problems(data)]
        if total > MAX_ART_CHANGE:
            problems.append(f"the change's models come to {total} bytes, over the {MAX_ART_CHANGE} one change may add")
        return problems

    def tests_held(self) -> dict[str, str]:
        """Each file under tests/ and a hash of its bytes ("link" for a link), never following one. The checks take it
        before any of the change's code runs and compare after each step (tests_moved): a task writes tests with its
        tools only (DECISIONS 163), never from code the checks ran."""
        found = {}
        for folder, folders, files in os.walk(self.real_root / TESTS, followlinks=False):
            for name in folders + files:
                path = Path(folder) / name
                relative = path.relative_to(self.real_root).as_posix()
                if path.is_symlink():
                    found[relative] = "link"
                elif path.is_file():
                    found[relative] = hashlib.sha256(path.read_bytes()).hexdigest()
        return found

    def tests_moved(self, held: dict[str, str]) -> list[str]:
        now = self.tests_held()
        return [f"{path} (changed while the checks ran)" for path in sorted(set(held) | set(now))
                if held.get(path) != now.get(path)]

    def add_uids(self) -> list[str]:
        """With the change staged: write a .uid beside each script or shader it adds that has none, as Godot's
        editor would, and return their paths. Without one, a script merges bare and the user's open editor then
        writes the .uid itself, an untracked file that blocks the next git pull bringing the same file. A .uid
        that is already there, whoever made it, is never replaced; a script that was deleted or moved away is
        not added, so it gets nothing. Only where Godot looks (not in a folder holding a .gdignore, such as
        docs/), and only a path a change may contain: the script's own folder, so the rules are unchanged."""
        added = self._git("diff", "--cached", "--name-only", "-z", "--no-renames", "--diff-filter=A", self.base,
                          raw=True)
        made = []
        for relative in filter(None, added.split("\0")):
            companion = relative + ".uid"
            if not relative.endswith(UID_SUFFIXES) or not may_change(companion) or not self._godot_scans(relative):
                continue
            if self._create_bytes(companion, (new_uid() + "\n").encode("ascii")):
                made.append(companion)
        return made

    def _godot_scans(self, relative: str) -> bool:
        """Whether Godot's editor sees this file: nothing hidden on its path, and no .gdignore in a folder above it."""
        parts = relative.split("/")
        if any(part.startswith(".") for part in parts):
            return False
        return not any(os.path.lexists(os.path.join(self.real_root, *parts[:depth], ".gdignore"))
                       for depth in range(1, len(parts)))

    def commit(self, message: str) -> str:
        problems = self.violations()
        if problems:
            raise PolicyError("The change touches files tasks may not change: " + ", ".join(problems))
        self._git("add", "--all")
        if self.add_uids():
            self._git("add", "--all")
        name, email = AUTHOR
        self._git("-c", f"user.name={name}", "-c", f"user.email={email}", "commit", "--quiet", "--no-verify",
                  "-m", message)
        sha = self._git("rev-parse", "HEAD")
        problems = check_range(self.repo, self.base, sha)
        if problems:
            raise PolicyError("The commit contains files tasks may not change: " + ", ".join(problems))
        return sha

    def stat(self, sha: str) -> dict:
        return parse_numstat(self._git("diff", "--numstat", self.base, sha))

    def carry(self, base: str, tip: str) -> list[str]:
        """Apply another task's saved work (base..tip) to this copy as uncommitted changes, so this task
        picks up where that one stopped and one commit holds all of it. The bake's outputs are left out:
        the checks bake them again. Returns the files carried."""
        problems = check_range(self.repo, base, tip)
        if problems:
            raise PolicyError("The saved work touches files tasks may not change: " + ", ".join(problems))
        excluded = [f":(exclude){path}" for path in BAKED]
        patch = subprocess.run([*GIT, "diff", "--binary", "--no-renames", base, tip, "--", ".", *excluded],
                               cwd=self.repo, capture_output=True, env=_env(), check=True).stdout
        if not patch.strip():
            return []
        applied = subprocess.run([*GIT, f"--git-dir={self.gitdir}", f"--work-tree={self.root}", "apply", "--index",
                                  "--3way", "--whitespace=nowarn", "-"],
                                 cwd=self.root, input=patch, capture_output=True, env=_env())
        if applied.returncode != 0:
            raise CarryFailed("The saved work no longer applies cleanly to your branch, so this task could not "
                              "continue it. It is still on its old branch.")
        return self.changes()

    def diff(self, sha: str, limit: int = 120_000) -> str:
        text = self._git("diff", "--stat", self.base, sha) + "\n\n" + self._git(
            "diff", self.base, sha, "--", ".", ":(exclude)scenes/*.scn")
        if len(text) > limit:
            text = text[:limit] + f"\n\n… diff truncated at {limit} characters."
        return text


def current_branch(repo: Path) -> str:
    """The branch checked out in repo, or "" when HEAD is detached."""
    name = git(repo, "symbolic-ref", "--quiet", "--short", "HEAD", check=False)
    return "" if not name or "fatal" in name or " " in name else name


def _contains(repo: Path, ref: str, commit: str) -> bool:
    return subprocess.run([*GIT, "merge-base", "--is-ancestor", commit, ref], cwd=repo, env=_env(),
                          capture_output=True).returncode == 0


def moved_on(repo: Path, base: str, started_on: str) -> str:
    """The owner's branch tip when it moved on since a task's copy was made from `base` (DECISIONS 212): the checkout
    still on the branch the task started from, holding `base`, at another commit. "" otherwise (nothing to bring the
    work onto: the same commit, another branch out, a detached HEAD, or history that no longer holds the base)."""
    if not started_on or current_branch(repo) != started_on:
        return ""
    head = git(repo, "rev-parse", "--verify", "HEAD^{commit}")
    return head if head != base and _contains(repo, head, base) else ""


def merge(repo: Path, branch: str, sha: str, base: str, title: str, started_on: str = "",
          check: Callable[[Path, str, str], list[str]] | None = None, who: str = "Builder") -> dict:
    """Apply exactly the reviewed commit to the user's checked-out branch, if that branch holds the commit the
    task started from (`started_on` names the branch it started on, when there was one).

    MergeBlocked leaves the approval waiting (the user can fix it and approve again);
    PolicyError means the change can never merge as it is. `check` is the committed range's check: Agora's own rules
    (check_range) unless another repository's are given (ProjectWorkspace.check_range)."""
    try:
        current = git(repo, "rev-parse", "--verify", f"refs/heads/{branch}^{{commit}}")
    except subprocess.CalledProcessError:
        raise PolicyError(f"Branch {branch} no longer exists; nothing was merged.") from None
    if current != sha:
        raise PolicyError(f"Branch {branch} changed after you reviewed it; nothing was merged.")
    problems = (check or check_range)(repo, base, sha)
    if problems:
        raise PolicyError("The change touches files tasks may not change: " + ", ".join(problems))
    into = current_branch(repo)
    if not into:
        raise MergeBlocked("Your repository is not on a branch (detached HEAD). Check out a branch, then approve again.")
    if not _contains(repo, "HEAD", base):
        # Merging here would bring the task's whole starting point along with the change, unreviewed.
        if started_on and started_on != into and _contains(repo, f"refs/heads/{started_on}", base):
            raise MergeBlocked(f"You're on branch {into}, but this task started from {started_on}. Switch back to "
                               f"{started_on} to merge it, then approve again.")
        raise MergeBlocked(f"You're on branch {into}, which doesn't have the commit this task started from "
                           f"({base[:7]}). Check out a branch that has it, then approve again. The change stays on "
                           f"branch {branch}.")
    dirty = git(repo, "status", "--porcelain", "--untracked-files=no")
    if dirty:
        count = len(dirty.splitlines())
        raise MergeBlocked(f"Your working copy has uncommitted changes ({count} file{'s' if count != 1 else ''}). "
                           "Commit or stash them, then approve again.")
    head = git(repo, "rev-parse", "HEAD")
    fast_forward = subprocess.run([*GIT, "merge-base", "--is-ancestor", head, sha], cwd=repo).returncode == 0
    if fast_forward:
        git(repo, "merge", "--ff-only", "--quiet", sha)
    else:
        result = subprocess.run([*GIT, "merge", "--no-ff", "--no-edit", "--quiet", "-m",
                                 f"Merge {who}'s change: {title}", sha], cwd=repo, capture_output=True, text=True)
        if result.returncode != 0:
            git(repo, "merge", "--abort", check=False)
            raise MergeConflict(f"Your branch has moved on and the change no longer merges cleanly. "
                              f"It stays on branch {branch} for you to merge by hand.")
    merged = git(repo, "rev-parse", "HEAD")
    git(repo, "branch", "-D", branch, check=False)
    # `before`: where the branch stood, so a change merged on its own can be undone exactly (undo_merge).
    return {"into": into, "sha": merged, "fast_forward": fast_forward, "before": head}


def undo_merge(repo: Path, before: str, merged: str, paths: list[str], title: str, who: str = "Builder") -> dict:
    """Undo a merge (before..merged) in the user's checkout with one new commit that puts `paths` (the change's own
    files) back as they were before it, keeping anything committed since. Only a clean undo is made: MergeBlocked
    (the user can fix it and press Undo again) for a detached HEAD, uncommitted changes or a branch without the merge;
    PolicyError when later commits changed the same lines. Returns {"into", "sha"} (the undo commit)."""
    into = current_branch(repo)
    if not into:
        raise MergeBlocked("Your repository is not on a branch (detached HEAD). Check out the branch it was merged "
                           "into, then press Undo again.")
    if not _contains(repo, "HEAD", merged):
        raise MergeBlocked(f"Your branch {into} doesn't have that change (another branch is checked out, or it was "
                           "already taken out). Check out the branch it was merged into, then press Undo again.")
    dirty = git(repo, "status", "--porcelain", "--untracked-files=no")
    if dirty:
        count = len(dirty.splitlines())
        raise MergeBlocked(f"Your working copy has uncommitted changes ({count} file{'s' if count != 1 else ''}). "
                           "Commit or stash them, then press Undo again.")
    if not paths:
        raise PolicyError("That change touched no files, so there is nothing to undo.")
    patch = subprocess.run([*GIT, "diff", "--binary", "--no-renames", merged, before, "--", *paths],
                           cwd=repo, capture_output=True, env=_env(), check=True).stdout
    if not patch.strip():
        raise PolicyError("Those files are already as they were before the change; nothing to undo.")
    checked = subprocess.run([*GIT, "apply", "--check", "--index", "--whitespace=nowarn", "-"], cwd=repo, input=patch,
                             capture_output=True, env=_env())
    if checked.returncode != 0:
        raise PolicyError("Later changes touched the same lines, so it can't be undone cleanly; nothing was changed. "
                          f"Ask {who} to take it out as a new task.")
    subprocess.run([*GIT, "apply", "--index", "--whitespace=nowarn", "-"], cwd=repo, input=patch,
                   capture_output=True, env=_env(), check=True)
    git(repo, "commit", "--quiet", "-m", f"Undo {who}'s change: {title}\n\nPut back as it was before {merged[:12]}, "
        "at the owner's request (Hyprtown).")
    return {"into": into, "sha": git(repo, "rev-parse", "HEAD")}


def discard_branch(repo: Path, branch: str, prefix: str = "builder/") -> None:
    if branch.startswith(prefix):
        git(repo, "branch", "-D", branch, check=False)


def worktree_gitdir(repo: Path, root: Path) -> Path | None:
    """The git directory of the worktree at root, found from the repository's own records of its worktrees,
    never from root/.git (the copy is where a task's code ran). None if git no longer knows it."""
    try:
        common = Path(git(repo, "rev-parse", "--path-format=absolute", "--git-common-dir"))
    except subprocess.CalledProcessError:
        return None
    wanted = os.path.realpath(root)
    for entry in sorted((common / "worktrees").glob("*")):
        try:
            recorded = (entry / "gitdir").read_text(encoding="utf-8").strip()
        except OSError:
            continue
        if os.path.realpath(os.path.dirname(recorded)) == wanted:
            return entry
    return None


def clone_untracked(repo: Path, root: Path) -> None:
    """Fetched assets and Godot's import cache aren't in git; bakes and renders need both.
    On APFS `cp -c` clones them copy-on-write: instant and no extra disk until changed."""
    for relative in ("assets/external", ".godot"):
        source = repo / relative
        target = root / relative
        if not source.exists() or target.exists():
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        cloned = subprocess.run(["cp", "-cR", str(source), str(target)], capture_output=True).returncode == 0
        if not cloned:
            shutil.copytree(source, target, symlinks=True, dirs_exist_ok=True)


def detached_copy(repo: Path, commit: str, root: Path) -> Path:
    """A throwaway worktree of one commit (e.g. the base a change is compared with), outside the repository."""
    remove_detached(repo, root)
    root.parent.mkdir(parents=True, exist_ok=True)
    git(repo, "worktree", "add", "--detach", "--quiet", str(root), commit)
    clone_untracked(repo, root)
    return root


def merged_copy(repo: Path, base: str, sha: str, root: Path) -> bool:
    """A throwaway copy of the user's branch with one change (base..sha) applied, as merging would leave it.
    Baked files are left out: bake the copy to see it. When the change no longer applies, the copy is the
    change's own commit instead, and this returns False."""
    problems = check_range(repo, base, sha)
    if problems:
        raise PolicyError("The change touches files tasks may not change: " + ", ".join(problems))
    detached_copy(repo, "HEAD", root)
    excluded = [f":(exclude){path}" for path in BAKED]
    patch = subprocess.run([*GIT, "diff", "--binary", "--no-renames", base, sha, "--", ".", *excluded],
                           cwd=repo, capture_output=True, env=_env(), check=True).stdout
    if not patch.strip():
        return True
    applied = subprocess.run([*GIT, "apply", "--3way", "--whitespace=nowarn", "-"], cwd=root, input=patch,
                             capture_output=True, env=_env())
    if applied.returncode == 0:
        return True
    detached_copy(repo, sha, root)
    return False


def remove_detached(repo: Path, root: Path) -> None:
    git(repo, "worktree", "remove", "--force", str(root), check=False)
    if root.exists():
        shutil.rmtree(root, ignore_errors=True)
    git(repo, "worktree", "prune", check=False)


# ---- the owner's other repositories (DECISIONS 148) ------------------------------------------------------------
#
# A contractor works in another of the owner's git repositories only if the owner lists it here, in code: the
# repository's folder, the one contractor whose tasks work there, and what those tasks may write. Everything else is
# Builder's machinery, unchanged: a private worktree per task outside the repository, every path checked here, links
# refused, the change re-checked before the commit and on the committed range before the merge, and the merge only on
# the owner's approval of that exact commit, into the branch their checkout has out, refused while it has uncommitted
# changes. The tasks' branches are `agora/<contractor>-<run>`, so the owner's own checkout, and whoever works in it
# (their own Claude Code session), is never touched before a merge they approve. Nothing is ever pushed.
#
# Nothing a project's task writes runs in the owner's game, so there is no DENIED_CODE check; its code runs only inside
# the sandbox's checks until the owner merges it and runs it themselves.
#
# Each entry:
#   path            the repository's folder (~ is the home folder)
#   contractor      whose tasks work there; no other contractor's
#   writable        folders (ending in "/") or single files, relative to the root, that tasks may write
#   suffixes        the kinds of text file they may write there
#   never           fnmatch patterns that stay off limits even inside `writable`
#   copy_untracked  gitignored folders copied into each task's worktree so it can read them; never committable
#                   (gitignored there too, and outside `writable`)
#   author          the commits' author
#
# Since Stage 6 (DECISIONS 176) the entries come from the project registry (projects.py): the shipped ones in
# data/projects.json, which only the owner edits and no task can write (data/ is outside WRITABLE), are PROJECTS, read
# once at start; the owner's own, in AGORA_HOME/projects.json, written only when they approve a project.add card, are
# looked up as they are now (project()). Each is checked as it is read (projects.check_entry: never Agora itself, the
# home folder or Agora's records; never git's own files; a shipped id or agent can't be taken again).
#
# The data project, the Lab lead's tasks, is the shipped entry, exactly
# as it was here: analysis code, write-ups, docs and tests (scripts/ findings/ docs/ tests/ README.md, .py .md .txt
# .sql); never data/ or outputs/ (gitignored, they name private people), .gitignore, CLAUDE.md (the owner's own Claude
# Code session reads it) or the records requests' private files (*.private.*).
PROJECTS: dict[str, dict] = projects_registry.shipped_rules()
PROJECT_BRANCH = "agora/"
# A desk's scratch folder (DECISIONS 214): a run of a desk that may read the web (lab_tasks.web_allowed) may write
# research notes and throwaway scripts here (the entry's suffixes) and run those scripts in the sandbox with the network.
# Nothing under it is ever committed, merged or applied: project_may_write refuses it, so check_range and every merge's
# re-check do too, whatever an entry lists, and ProjectWorkspace leaves it out of the change and the commit.
SCRATCH = "scratch/"


def scratch_path(relative: str) -> bool:
    return relative.rstrip("/") == SCRATCH.rstrip("/") or relative.startswith(SCRATCH)


def scratch_may_write(entry: dict, relative: str) -> bool:
    """Whether a run may write this path in its scratch folder (never committed: project_may_write refuses it)."""
    parts = relative.split("/")
    return (relative.startswith(SCRATCH) and len(parts) > 1
            and not any(part.startswith(".git") or part in ("", ".", "..") for part in parts)
            and Path(relative).suffix in entry["suffixes"]
            and not any(fnmatch(relative, pattern) for pattern in entry["never"]))


def project(project_id: str) -> dict | None:
    """A listed project's entry, with its id and its root as a path; None for anything not listed."""
    entry = PROJECTS.get(project_id)
    if entry is None and isinstance(project_id, str) and project_id not in PROJECTS:
        entry = projects_registry.owner_rules(project_id)
    if entry is None:
        return None
    return {**entry, "id": project_id, "root": Path(os.path.expanduser(entry["path"]))}


def project_may_write(entry: dict, relative: str) -> bool:
    """Whether a task in that project may write (and so its change may contain) this repository-relative path."""
    parts = relative.split("/")
    if any(part.startswith(".git") or part in ("", ".", "..") for part in parts) or scratch_path(relative):
        return False  # scratch/ is never part of a change (DECISIONS 214)
    inside = any(relative.startswith(place) if place.endswith("/") else relative == place
                 for place in entry["writable"])
    return (inside and Path(relative).suffix in entry["suffixes"]
            and not any(fnmatch(relative, pattern) for pattern in entry["never"]))


def project_check_range(entry: dict, repo: Path, base: str, head: str) -> list[str]:
    """Problems with that project's committed change base..head: links, nested repositories and paths outside its
    rules."""
    raw = git(repo, "diff", "--raw", "-z", "--no-renames", "--no-abbrev", base, head, raw=True)
    fields = raw.split("\0")
    problems = []
    for index in range(0, len(fields) - 1, 2):
        meta, path = fields[index], fields[index + 1]
        if not meta.startswith(":"):
            continue
        if meta[1:].split(" ")[1] in ("120000", "160000"):
            problems.append(f"{path} (a link or nested repository)")
        elif not project_may_write(entry, path):
            problems.append(path)
    return problems


# What the Python a Lab change adds may not do and still go into the owner's checkout on its own (DECISIONS 168,
# security fix A): reach the network, run programs, or evaluate, load or import code by name. The project's scripts run
# with the network inside their own sandbox (DECISIONS 158), but unsandboxed when the owner runs them after a merge, so
# such a change asks once, naming the lines (lab_merge.refusal), instead of merging on its own; the owner's approval of
# that exact commit still merges it. What it matches (DECISIONS 223): the HTTP clients (_FETCHING: urllib, urllib3,
# requests, httpx, aiohttp, http.client), the standard library's other network modules and the clients a project could
# vendor (_OTHER_NET: socket, socketserver, http.server, ftplib, smtplib, poplib, imaplib, nntplib, telnetlib, xmlrpc,
# pycurl, websocket(s), asyncio's connections and servers), and what runs programs or code (_PROGRAMS: subprocess,
# importlib, pty, ctypes, cffi, runpy, webbrowser, os.system/popen/exec*/spawn*/posix_spawn*, eval, exec,
# __import__). It checks the code a change commits, line by line, comments included: a speed bump, not a proof. It
# doesn't watch traffic (a run's scripts reach any site while the run works, when the entry gives them the network), and
# code that hides what it calls (a name built from parts, getattr, a module already in the project) isn't seen.
_FETCHING = r"urllib\d?|requests|httpx|aiohttp|http\.client"
_OTHER_NET = (r"socket|socketserver|http\.server|ftplib|smtplib|poplib|imaplib|nntplib|telnetlib|xmlrpc|pycurl"
              r"|websockets?")
_PROGRAMS = r"subprocess|importlib|pty|ctypes|cffi|runpy|webbrowser"
_MODULES = f"{_FETCHING}|{_OTHER_NET}|{_PROGRAMS}"
_OS_RUNS = r"system|popen|exec\w*|spawn\w*|posix_spawn\w*"
_CONNECTS = (r"open_connection|open_unix_connection|start_server|start_unix_server|create_connection"
             r"|create_datagram_endpoint")
PROJECT_DENIED_CODE = re.compile(
    rf"\b(?:import|from)\s+(?:{_MODULES})\b"
    rf"|\bimport\s+[\w., ]*\b(?:{_MODULES})\b"
    rf"|\b(?:{_MODULES})\s*\."
    r"|\bfrom\s+http\s+import\s+[\w, ()]*\b(?:client|server)\b"
    rf"|\bfrom\s+os\s+import\s+[\w, ()]*\b(?:{_OS_RUNS})\b"
    rf"|\bos\s*\.\s*(?:{_OS_RUNS})\b"
    rf"|\b(?:{_CONNECTS})\s*\("
    r"|\b(?:eval|exec|__import__)\s*\(")


# The same for a Node project's JavaScript (DECISIONS 205, 223): Node's own modules that reach the network, run programs
# or evaluate code, eval or new Function, and the network calls a browser and Node (18 and later) both have without an
# import: fetch(), XMLHttpRequest, WebSocket, EventSource and sendBeacon (JS_FETCH). A fetch(), EventSource or
# sendBeacon whose address is a relative literal ("data/states.json", './x', `data/${name}.json`, '/api') is a site
# reading its own files and isn't counted; one with an absolute or computed address is. A speed bump like the Python's.
_JS_RELATIVE = r"""["'`](?![A-Za-z][A-Za-z0-9+.\-]*:|[/\\][/\\]|\$\{)"""
JS_FETCH = re.compile(
    rf"""(?:(?<![\w$.])|\b(?:window|globalThis|self)\s*\.\s*)fetch\s*\(\s*(?!{_JS_RELATIVE})"""
    rf"""|\bsendBeacon\s*\(\s*(?!{_JS_RELATIVE})|\bEventSource\s*\(\s*(?!{_JS_RELATIVE})"""
    r"""|\bXMLHttpRequest\b""")
JS_SOCKETS = re.compile(r"\bWebSocket\s*\(")
PROJECT_DENIED_JS = re.compile(
    r"""(?:\brequire\s*\(\s*|\bfrom\s*|\bimport\s*\(\s*|\bimport\s+)["'](?:node:)?"""
    r"""(?:child_process|net|http|https|http2|dgram|tls|dns|vm|cluster|inspector)["']"""
    r"""|\b(?:eval|Function)\s*\(|\bnew\s+Function\b|\bprocess\s*\.\s*(?:binding|dlopen)\b"""
    rf"""|{JS_FETCH.pattern}|{JS_SOCKETS.pattern}""")
JS_SUFFIXES = (".js", ".mjs", ".cjs", ".ts", ".mts", ".cts", ".jsx", ".tsx", ".vue", ".svelte")
# What in package.json decides which third-party code is installed or which command lines the owner's `npm run` hands to
# a shell: a change to any of them asks once.
NPM_FIELDS = ("dependencies", "devDependencies", "optionalDependencies", "peerDependencies", "bundleDependencies",
              "bundledDependencies", "overrides", "scripts", "workspaces")
NPM_LOCKS = ("package-lock.json", "npm-shrinkwrap.json", "yarn.lock", "pnpm-lock.yaml")


def _json_at(repo: Path, commit: str, path: str) -> dict:
    import json
    try:
        data = json.loads(git(repo, "show", f"{commit}:{path}", raw=True))
    except (subprocess.CalledProcessError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def npm_changes(repo: Path, base: str, head: str, paths: list[str]) -> list[str]:
    """What a change does to a Node project's packages or npm scripts, in words: each package.json whose NPM_FIELDS
    changed, and each lockfile it changes."""
    found: list[str] = []
    for path in paths:
        name = path.rsplit("/", 1)[-1]
        if name == "package.json":
            before, after = _json_at(repo, base, path), _json_at(repo, head, path)
            changed = [field for field in NPM_FIELDS if before.get(field) != after.get(field)]
            if changed:
                found.append(f"{path} changes its {', '.join(changed)}")
        elif name in NPM_LOCKS:
            found.append(f"{path} changes which packages are installed")
    return found


def project_denied_code(repo: Path, base: str, head: str) -> list[str]:
    """Each added Python line in base..head that PROJECT_DENIED_CODE matches, and each added JavaScript line that
    PROJECT_DENIED_JS does, as "<path> adds “<what>”" (at most one entry per file and call), then what the change does
    to its npm packages or scripts (npm_changes), for the card that asks."""
    added = added_lines(git(repo, *DIFF_ADDED, base, head, raw=True))
    found: list[str] = []
    for path, lines in added.items():
        pattern = PROJECT_DENIED_CODE if path.endswith(".py") else PROJECT_DENIED_JS if path.endswith(JS_SUFFIXES) \
            else None
        if pattern is None:
            continue
        seen: set[str] = set()
        for line in lines:
            for match in pattern.finditer(line):
                name = re.sub(r"\s+", " ", match.group(0)).strip(" (.")
                if name not in seen:
                    seen.add(name)
                    found.append(f"{path} adds “{name}”")
    changed = git(repo, "diff", "--name-only", "-z", "--no-renames", base, head, raw=True).split("\0")
    return found + npm_changes(repo, base, head, [p for p in changed if p])


# Allowed sites (DECISIONS 211). A desk's entry may list the sites its code may download from (network.allow, which only
# the owner sets: their registry, or a project.add card they approve). A change whose only reason to ask is downloading
# applies on its own like any passing change when every site its code names is on that list (a listed site covers its
# subdomains). Downloading means: each PROJECT_DENIED_CODE match it adds is an HTTP client (FETCHES: urllib, urllib3,
# requests, httpx, aiohttp, http.client) and nothing else on that list (NOT_FETCHES: no other network module, socket,
# program, evaluated or imported-by-name code), each PROJECT_DENIED_JS match is one of JavaScript's own HTTP calls
# (JS_FETCH: fetch() with an absolute or computed address, XMLHttpRequest, EventSource, sendBeacon; DECISIONS 223) and
# not a WebSocket or Node module, and it changes no npm packages or scripts. The sites: every address in the lines it
# adds (prose and the site's own files aside, SITE_FILES: a page's links aren't downloads its scripts make, DECISIONS
# 205), and every address anywhere in each Python or JavaScript file where it adds a download, an http.client
# connection's host (CONNECTION) among them. An unknown or computed site counts as off the list: an address built from
# parts ("https://{host}/", "https://" + host, a %-placeholder, user@host), a scheme without a host (file://), a bare
# address or one-word host, or a download that names no site at all. A speed bump like PROJECT_DENIED_CODE, not a proof:
# it reads the code a change commits, never the traffic, so an address read at run time from elsewhere (an argument, an
# older module, a downloaded page) isn't seen, and a run's own scripts, which have the network while the run works when
# the entry gives it, reach any site then.
FETCHES = re.compile(rf"\b(?:{_FETCHING})\b|\bfrom http import [\w, ()]*\bclient\b")
NOT_FETCHES = re.compile(rf"\b(?:{_OTHER_NET}|{_PROGRAMS}|{_OS_RUNS}|{_CONNECTS}|eval|exec|__import__)\b"
                         r"|\bfrom http import [\w, ()]*\bserver\b")
# An http.client connection names its host without a scheme: HTTPSConnection("api.weather.gov", 443).
CONNECTION = re.compile(r"""\bHTTPS?Connection\s*\(\s*(?:host\s*=\s*)?([rRbBuUfF]{0,2})(["'])([^"'\n]*)\2\s*([,)]?)""")
SITE_FILES = (".md", ".markdown", ".rst", ".html", ".htm", ".css", ".svg") + JS_SUFFIXES
ADDRESS = re.compile(r"\b([A-Za-z][A-Za-z0-9+.\-]{0,20})://([^/?#\s\"'`<>\\]*)")
NETLOC = re.compile(r"^([A-Za-z0-9.\-]+)(?::\d{1,5})?$")
# A literal that ends right after the site and is joined to more than a path ("https://weather.gov" + ".evil.com").
JOINED = re.compile(r"""["']\s*(?:[rRbBuUfF]{0,2}["'](?![/?#"'])|\+\s*(?![rRbBuUfF]{0,2}["'][/?#])\S)""")
# XML namespaces are names, never fetched: an .xlsx reader or an SVG writer names them.
NAMESPACES = ("www.w3.org", "schemas.openxmlformats.org", "schemas.microsoft.com", "purl.org", "ns.adobe.com")


def site_allowed(host: str, allow: tuple[str, ...] | list[str]) -> bool:
    return any(host == site or host.endswith("." + site) for site in allow)


def _connections(text: str) -> list[tuple[str, str]]:
    """Each http.client connection's host as _addresses gives a site: "" when it is built from parts."""
    found = []
    for match in CONNECTION.finditer(text):
        netloc = NETLOC.match(match.group(3))
        built = "f" in match.group(1).lower() or not match.group(4) or not netloc
        found.append((match.group(0)[:60], "" if built else netloc.group(1).lower().strip(".")))
    return found


def _addresses(text: str) -> list[tuple[str, str]]:
    """Each address in text as (its words, its site); the site is "" when it is built from parts or has no host."""
    found = []
    for match in ADDRESS.finditer(text):
        shown = (match.group(0) + text[match.end():match.end() + 24].split("\n", 1)[0])[:60]
        netloc = NETLOC.match(match.group(2))
        host = netloc.group(1).lower().strip(".") if netloc else ""
        if host and JOINED.match(text, match.end()):
            host = ""
        found.append((shown, host))
    return found


def offsite(repo: Path, base: str, head: str, allow: tuple[str, ...] | list[str],
            hosts: list[str] | None = None) -> list[str]:
    """Why the change base..head still asks under these allowed sites, in words: [] when its only reason to ask is
    downloading, from listed sites alone (the rule above). `hosts`, when given, gets the sites it names that aren't on
    the list (for "Approve and allow these sites", DECISIONS 222)."""
    added = added_lines(git(repo, *DIFF_ADDED, base, head, raw=True))
    why: list[str] = []
    fetching: list[str] = []
    for path, lines in added.items():
        if path.endswith(".py"):
            for line in lines:
                for match in PROJECT_DENIED_CODE.finditer(line):
                    words = re.sub(r"\s+", " ", match.group(0)).strip(" (.")
                    if FETCHES.search(words) and not NOT_FETCHES.search(words):
                        fetching += [path] if path not in fetching else []
                    elif f"{path} adds “{words}”" not in why:
                        why.append(f"{path} adds “{words}”, which isn't a download")
        elif path.endswith(JS_SUFFIXES):
            for line in lines:
                for match in PROJECT_DENIED_JS.finditer(line):
                    if JS_FETCH.fullmatch(match.group(0)):
                        fetching += [path] if path not in fetching else []
                    elif f"{path} reaches Node's network or programs" not in why:
                        why.append(f"{path} reaches Node's network or programs"
                                   + (" (a WebSocket)" if JS_SOCKETS.fullmatch(match.group(0)) else ""))
    changed = git(repo, "diff", "--name-only", "-z", "--no-renames", base, head, raw=True).split("\0")
    why += npm_changes(repo, base, head, [p for p in changed if p])
    texts = [(path, "\n".join(lines)) for path, lines in added.items() if not path.lower().endswith(SITE_FILES)]
    texts += [(path, git(repo, "show", f"{head}:{path}", raw=True)) for path in fetching]
    named, off, built = set(), [], []
    for path, text in texts:
        for shown, host in _addresses(text) + _connections(text):
            if host in NAMESPACES:
                continue
            if not host:
                built += [f"{path} builds an address from parts (“{shown}”)"] if len(built) < 3 else []
            elif projects_registry.SITE.match(host) and site_allowed(host, allow):
                named.add(host)
            elif host not in off:
                off.append(host)
    why += built
    if off:
        why.append("it names " + ", ".join(off[:6]) + (" …" if len(off) > 6 else "") + ", not on your allowed sites")
    if fetching and not named and not off and not built:
        why.append("it downloads without naming a site, so where from can't be told")
    if hosts is not None:
        hosts.extend(off)
    return why


def project_merge(entry: dict, repo: Path, branch: str, sha: str, base: str, title: str, started_on: str = "") -> dict:
    """merge(), under that project's rules: exactly the reviewed commit, re-checked, into the owner's branch."""
    if not branch.startswith(PROJECT_BRANCH):
        raise PolicyError(f"{branch} is not a branch a project's task made; nothing was merged.")
    return merge(repo, branch, sha, base, title, started_on,
                 check=lambda r, b, h: project_check_range(entry, r, b, h), who=entry["author"][0])


class ProjectWorkspace(Workspace):
    """One task's git worktree of a listed project (PROJECTS), on its own `agora/` branch, under that project's rules
    instead of Agora's."""

    def __init__(self, repo: Path, root: Path, gitdir: Path, branch: str, base: str, started_on: str = "", *,
                 entry: dict):
        super().__init__(repo, root, gitdir, branch, base, started_on)
        self.entry = entry
        self.scratch = False  # whether this run may write scratch/ (lab_tasks.web_allowed sets it; DECISIONS 214)

    @classmethod
    def create(cls, project_id: str, run_id: str, repo: Path | None = None) -> "ProjectWorkspace":  # type: ignore[override]
        """`repo` is the project's folder (the server passes the listed one; tests and the offline server a copy)."""
        entry = project(project_id)
        if entry is None:
            raise PolicyError(f"{project_id} is not a repository tasks may work in.")
        if not re.match(r"^run_[a-z0-9]+$", run_id):
            raise ValueError(f"invalid run id {run_id!r}")
        repo = Path(repo or entry["root"]).resolve()
        base = git(repo, "rev-parse", "--verify", "HEAD^{commit}")
        started_on = current_branch(repo)
        branch = f"{PROJECT_BRANCH}{entry['contractor']}-{run_id.replace('_', '-')}"
        root = agora_home() / "worktrees" / run_id
        root.parent.mkdir(parents=True, exist_ok=True)
        git(repo, "worktree", "add", "--quiet", "-b", branch, str(root), base)
        gitdir = Path(git(root, "rev-parse", "--absolute-git-dir"))
        workspace = cls(repo, root, gitdir, branch, base, started_on, entry=entry)
        workspace._clone_untracked()
        workspace.initial_links = workspace.links()
        return workspace

    def _clone_untracked(self) -> None:
        """The project's gitignored folders a task may read (copy_untracked), copied as they are; links stay links,
        which the tools refuse to follow."""
        for folder in self.entry.get("copy_untracked", ()):
            source = self.repo / folder
            target = self.root / folder
            if source.is_dir() and not source.is_symlink() and not target.exists():
                shutil.copytree(source, target, symlinks=True)

    def may_change(self, relative: str) -> bool:
        """What the run may write: the entry's places, and its scratch folder when it has one (never committed)."""
        return project_may_write(self.entry, relative) or (self.scratch and scratch_may_write(self.entry, relative))

    def changes(self) -> list[str]:
        """The change, without scratch/: what's there is never committed, so it is no part of what the run hands over,
        its checks, conflicts or rules (DECISIONS 214)."""
        return [path for path in super().changes() if not scratch_path(path)]

    def _check_writable(self, relative: str) -> None:  # type: ignore[override]
        if not project_may_write(self.entry, relative):
            places = ", ".join(self.entry["writable"])
            kinds = ", ".join(self.entry["suffixes"])
            raise PolicyError(f"Not permitted: {relative}. Tasks in this project may only write {kinds} files under "
                              f"{places}, and never {', '.join(self.entry['never'])}.")

    def violations(self) -> list[str]:
        problems = []
        for relative in self.changes():
            target = self.root / relative
            if target.is_symlink():
                problems.append(f"{relative} (a link)")
            elif target.is_dir() and (target / ".git").exists():
                problems.append(f"{relative} (a nested repository)")
            elif not project_may_write(self.entry, relative.rstrip("/")):
                problems.append(relative)
        return problems

    def add_uids(self) -> list[str]:
        return []  # not a Godot project

    def check_range(self, base: str, head: str) -> list[str]:
        return project_check_range(self.entry, self.repo, base, head)

    def commit(self, message: str) -> str:
        problems = self.violations()
        if problems:
            raise PolicyError("The change touches files tasks may not change: " + ", ".join(problems))
        self._git("add", "--all", "--", ".", f":(exclude){SCRATCH}")  # scratch/ stays out (DECISIONS 214)
        name, email = self.entry["author"]
        self._git("-c", f"user.name={name}", "-c", f"user.email={email}", "commit", "--quiet", "--no-verify",
                  "-m", message)
        sha = self._git("rev-parse", "HEAD")
        problems = self.check_range(self.base, sha)
        if problems:
            raise PolicyError("The commit contains files tasks may not change: " + ", ".join(problems))
        return sha

    def carry(self, base: str, tip: str) -> list[str]:
        problems = self.check_range(base, tip)
        if problems:
            raise PolicyError("The saved work touches files tasks may not change: " + ", ".join(problems))
        patch = subprocess.run([*GIT, "diff", "--binary", "--no-renames", base, tip], cwd=self.repo,
                               capture_output=True, env=_env(), check=True).stdout
        if not patch.strip():
            return []
        applied = subprocess.run([*GIT, f"--git-dir={self.gitdir}", f"--work-tree={self.root}", "apply", "--index",
                                  "--3way", "--whitespace=nowarn", "-"],
                                 cwd=self.root, input=patch, capture_output=True, env=_env())
        if applied.returncode != 0:
            raise CarryFailed("The saved work no longer applies cleanly to your branch, so this task could not "
                              "continue it. It is still on its old branch.")
        return self.changes()

    def onto(self, head: str) -> list[str]:
        """Bring the task's uncommitted work onto `head`, the owner's branch as it is now, when it moved on since the
        copy was made (DECISIONS 212): the work as one patch against the old base, the copy reset to `head`, the patch
        applied with a three-way merge. Returns the paths left with conflict markers ([] when clean); the copy's base
        is `head` either way. CarryFailed, with the work put back on the old base unchanged, when it can't apply at all.
        Only plain files move: a change holding a link or a path outside the rules is left alone (the commit refuses
        it anyway)."""
        if self.violations() or self.new_links():
            raise CarryFailed("The work holds something tasks may not change, so it stays on its old base.")
        self._git("add", "--all")
        patch = subprocess.run([*GIT, f"--git-dir={self.gitdir}", f"--work-tree={self.root}", "diff", "--cached",
                                "--binary", "--no-renames", self.base], cwd=self.root, capture_output=True,
                               env=_env(), check=True).stdout
        apply = [*GIT, f"--git-dir={self.gitdir}", f"--work-tree={self.root}", "apply", "--index", "--whitespace=nowarn"]
        self._git("reset", "--quiet", "--hard", head)
        self.initial_links |= self.links()  # the owner's own links that came with their commits
        applied = subprocess.run([*apply, "--3way", "-"], cwd=self.root, input=patch, capture_output=True, env=_env())
        conflicted = [p for p in self._git("diff", "--name-only", "-z", "--diff-filter=U", raw=True).split("\0") if p]
        if applied.returncode != 0 and not conflicted:
            self._git("reset", "--quiet", "--hard", self.base)
            subprocess.run([*apply, "-"], cwd=self.root, input=patch, capture_output=True, env=_env(), check=True)
            self._git("reset", "--quiet")
            raise CarryFailed("The work doesn't apply to your branch as it is now, so it stays on its old base.")
        self._git("reset", "--quiet")  # the work uncommitted again, as before; conflicted files keep their markers
        self.base = head
        return sorted(conflicted)
