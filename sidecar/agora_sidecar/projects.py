"""Project desks (Stage 6, DECISIONS 176): one registry of the owner's repositories that agents work in, each entry a
desk with its own agent, rules, checks and limits, mirroring the rubric (new_rubric() writes its template).

    data/projects.json                    shipped entries (the data project, the Lab: exactly what the code held)
    AGORA_HOME/projects.json              the owner's own entries, written only by approving a project.add card

Why: each project keeps its own context without locking a whole area of the world to one repository.

An entry is enforcement: it says which folder a desk's tasks may change (writable, suffixes, never), what they may
read, how their scripts run (the project's venv Python, its data read-only, its results folder writable, the network or
not), which checks a change must pass, whether a passing change applies on its own, and from which sites its code
may download and still apply on its own (network.allow, DECISIONS 211), and which of the owner's API keys its scripts
get (network.keys, DECISIONS 222). So:
- Only the owner edits either file. No tool an agent can call writes them. The writers run only on the owner's press in
  Approvals (Charter.resolve), never on a charter level (each card is filed with Charter.file, which never resolves
  itself): register() for a project.add or project.new card, and widen() for "Approve and allow these sites" on a
  desk's merge card or a project.access card (DECISIONS 222). The Mason's tasks can't write data/ (WRITABLE).
- check_entry() validates every entry as it is read; an owner entry that doesn't check out is left out and logged,
  never guessed at. An owner entry may not reuse a shipped id or agent, any founding agent's id, or point at Agora
  itself, the home folder or a folder holding it.
- workspace.project() reads the rules from here: shipped entries are workspace.PROJECTS (pinned in its tests), owner
  entries are looked up as they are now. Everything else (ProjectWorkspace, project_check_range, project_merge, the
  checks, the script sandbox) is the Lab's machinery, unchanged, under each entry's own rules.

What an entry can grant, in plain words, is grants_text(): the card shows it, with a dry run of the entry's checks in
the sandbox against the project as it is (dry_run()).
"""
from __future__ import annotations

import asyncio
import keyword
import json
import logging
import os
import re
import secrets
import shlex
import shutil
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

from . import models, node_tools
from .store import REPO_ROOT, agora_home, write_json

log = logging.getLogger("agora")

SHIPPED_PATH = REPO_ROOT / "data" / "projects.json"
OWN = "projects.json"
TEMPLATES = REPO_ROOT / "data" / "personas" / "templates"
RUBRICS = REPO_ROOT / "docs" / "projects"  # optional: a checkout may keep rubric files here; none ship
ADD = "project.add"  # the request kind: always waits for the owner (it grants write access)
LAB_PROJECT = "data-project"
LAB_AGENT = "lab"
KINDS = ("code", "research", "writing", "data", "mixed")
BUILTIN_CHECKS = ("compile", "names", "unittest", "findings")
SHARES = ("counts", "files", "full")
MODELS = ("sonnet", "opus", "haiku")
ID = re.compile(r"^[a-z][a-z0-9-]{1,40}$")
AGENT_ID = re.compile(r"^[a-z][a-z0-9-]{1,30}$")
NAME = re.compile(r"^[A-Za-z][A-Za-z0-9' -]{0,31}$")
SUFFIX = re.compile(r"^\.[A-Za-z0-9]{1,10}$")
PLACE = re.compile(r"^[A-Za-z0-9_][A-Za-z0-9_.\-/]{0,120}$")
PATTERN = re.compile(r"^[A-Za-z0-9_.*?\-/\[\]]{1,120}$")
SCRIPTS = re.compile(r"^([A-Za-z0-9_][A-Za-z0-9_\-/]{0,60})/\*\.py$")
# A site its code may download from (network.allow, DECISIONS 211): a plain lowercase name with at least two labels,
# like weather.gov; it covers its subdomains (api.weather.gov). No scheme, path, port, wildcard or address.
SITE = re.compile(r"^(?=.{4,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{0,61}[a-z0-9]$")
MOST_SITES = 40
# An API key a desk's scripts get as an environment variable (network.keys, DECISIONS 222): its name, which says what it
# is (NOAA_API_KEY, API_DATA_GOV_KEY). The value is only in the owner's keyring (desk_keys.py), never in an entry.
KEY_NAME = re.compile(r"^[A-Z][A-Z0-9_]{0,58}_(?:KEY|TOKEN)$")
MOST_KEYS = 8
INTERPRETER = ".venv/bin/python"
# A new desk's Claude Code runs a day (DECISIONS 214). An entry that names its own
# limits.runs_per_day keeps it.
RUNS_PER_DAY = 30
SCRATCH = "scratch/"  # a desk run's never-committed folder (workspace.SCRATCH): no data or results folder in it
# The capabilities a desk's agent holds (data/charter.json must have each): reading and working on its project, and its
# notebook. "Applies its project changes" is at Do and tell me only when the entry's auto_apply says so.
DESK_GRANTS = ("memory.notebook", "project.read", "project.change", "project.merge")
# The conversation verbs the other agents have, which a desk's agent holds as well (DECISIONS 227: being told to stop
# its work, or to come and say when it's done): keeping an eye on its own work for the owner,
# coming to find them, asking Genesis (its runs too), and charts of its project's files. The Charter adds them at Do and
# tell me when it loads a desk's agent (talk_levels); a sensitive desk gets no charts (counts only outside its desk).
DESK_TALK = ("owner.watch", "owner.find", "genesis.ask", "chart.make")
DESK_ACCENTS = ["7f9aab", "98a878", "b7a06a", "a595b8", "8fa38e", "b98f73"]
README_CHARS = 1400
CLAUDE_MD_CHARS = 900
DRY_RUN_TIMEOUT = 300.0


class EntryError(ValueError):
    """An entry that doesn't check out, in plain words."""


def now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def _read(path: Path) -> list:
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return []
    except (OSError, ValueError):
        log.warning("%s can't be read; its projects are left out", path)
        return []
    items = raw.get("projects") if isinstance(raw, dict) else raw
    return items if isinstance(items, list) else []


# ---- checking an entry -------------------------------------------------------------------------------------------

def _strings(value: object, where: str, check: re.Pattern, most: int = 20) -> tuple[str, ...]:
    if value is None:
        return ()
    if not isinstance(value, list) or len(value) > most or not all(isinstance(v, str) for v in value):
        raise EntryError(f"{where} must be a list of at most {most} strings")
    for item in value:
        if any(part.startswith(".git") for part in item.split("/")):
            raise EntryError(f"{where}: {item!r} is git's own; no desk touches it")
        if not check.match(item) or ".." in item.split("/") or item.startswith("/"):
            raise EntryError(f"{where}: {item!r} isn't a plain path or pattern inside the project")
    return tuple(value)


def _sites(value: object) -> tuple[str, ...]:
    """network.allow, checked: the sites a desk's code may download from and still apply on its own."""
    if value is None:
        return ()
    if not isinstance(value, list) or len(value) > MOST_SITES or not all(isinstance(v, str) for v in value):
        raise EntryError(f"network.allow is a list of at most {MOST_SITES} sites, like weather.gov")
    for site in value:
        if not SITE.match(site):
            raise EntryError(f"network.allow: {site!r} isn't a plain site name like weather.gov (lowercase, no "
                             "https://, path, port or *)")
    return tuple(dict.fromkeys(value))


def _keys(value: object) -> tuple[str, ...]:
    """network.keys, checked: the names of the owner's API keys its scripts get (desk_keys.py holds the values)."""
    if value is None:
        return ()
    if not isinstance(value, list) or len(value) > MOST_KEYS or not all(isinstance(v, str) for v in value):
        raise EntryError(f"network.keys is a list of at most {MOST_KEYS} key names, like NOAA_API_KEY")
    for name in value:
        if not KEY_NAME.match(name):
            raise EntryError(f"network.keys: {name!r} isn't a key's name like NOAA_API_KEY (capitals, digits and _, "
                             "ending in _KEY or _TOKEN)")
    return tuple(dict.fromkeys(value))


def site_names(words: str) -> list[str]:
    """The sites a rubric's "Sites its code may download from" names, as network.allow wants them: lowercase, without
    a scheme, path or port (so `https://www.weather.gov/data` is www.weather.gov)."""
    found = []
    for word in _list(words):
        host = re.sub(r"^[a-z][a-z0-9+.\-]*://", "", word.lower()).split("/", 1)[0].split(":", 1)[0].strip(".")
        if host and host not in found:
            found.append(host)
    return found


def _home_like(path: str) -> bool:
    home = os.path.realpath(Path.home())
    real = os.path.realpath(path)
    return real == "/" or home == real or home.startswith(real.rstrip("/") + "/")


def check_entry(raw: object, shipped: bool = False, seed_ids: tuple[str, ...] = ()) -> dict:
    """The entry, normalised (tuples, defaults filled), or EntryError saying what's wrong. `seed_ids`: the founding
    agents' ids, which an owner entry may not take."""
    if not isinstance(raw, dict):
        raise EntryError("an entry must be an object")
    project_id = raw.get("id")
    if not isinstance(project_id, str) or not ID.match(project_id):
        raise EntryError("id must be 2-41 lowercase letters, digits or dashes, starting with a letter")
    name = " ".join(str(raw.get("name") or "").split())
    if not 2 <= len(name) <= 60:
        raise EntryError("name is required (2-60 characters)")
    path = raw.get("path")
    if not isinstance(path, str) or not path.strip():
        raise EntryError("path is required: the project's folder")
    folder = os.path.abspath(os.path.expanduser(path.strip()))
    if _home_like(folder):
        raise EntryError("path may not be the home folder or a folder holding it")
    real = os.path.realpath(folder)
    agora = os.path.realpath(REPO_ROOT)
    if real == agora or real.startswith(agora + "/") or agora.startswith(real + "/"):
        raise EntryError("path may not be Hyprtown itself (the Mason's, under its own rules) or hold it")
    home_folder = os.path.realpath(agora_home())
    if real == home_folder or real.startswith(home_folder + "/") or home_folder.startswith(real + "/"):
        raise EntryError("path may not be Hyprtown's own records folder or hold it")
    kind = raw.get("kind", "code")
    if kind not in KINDS:
        raise EntryError(f"kind must be one of {', '.join(KINDS)}")
    agent = raw.get("agent") if isinstance(raw.get("agent"), dict) else {}
    agent_id = agent.get("id")
    if not isinstance(agent_id, str) or not AGENT_ID.match(agent_id):
        raise EntryError("agent.id must be 2-31 lowercase letters, digits or dashes")
    if not shipped and agent_id in seed_ids:
        raise EntryError(f"agent.id {agent_id!r} is a founding agent's; a desk gets an agent of its own")
    agent_name = " ".join(str(agent.get("name") or "").split())
    if not NAME.match(agent_name):
        raise EntryError("agent.name is required: up to 32 letters, digits, spaces, dashes or apostrophes")
    writable = _strings(raw.get("writable"), "writable", PLACE)
    if not writable:
        raise EntryError("writable is required: the folders (ending in /) or files its tasks may change")
    suffixes = tuple(raw.get("suffixes") or ())
    if not suffixes or not all(isinstance(s, str) and SUFFIX.match(s) for s in suffixes) or len(suffixes) > 20:
        raise EntryError("suffixes is required: the file types its tasks may write, like .py or .md")
    never = _strings(raw.get("never"), "never", PATTERN, 40)
    copy_untracked = _strings(raw.get("copy_untracked"), "copy_untracked", PLACE)
    if any(not place.endswith("/") for place in copy_untracked):
        raise EntryError("copy_untracked lists folders, each ending in /")
    readable = raw.get("readable") if isinstance(raw.get("readable"), dict) else {}
    paths = []
    for item in readable.get("paths") or []:
        if not (isinstance(item, list) and len(item) == 2 and isinstance(item[0], str)
                and isinstance(item[1], list)):
            raise EntryError("readable.paths holds [place, [suffixes]] pairs")
        _strings([item[0]], "readable.paths", PLACE)
        kinds = tuple(item[1])
        if not all(isinstance(s, str) and SUFFIX.match(s) for s in kinds):
            raise EntryError(f"readable.paths: the suffixes for {item[0]} must look like .md")
        paths.append((item[0], kinds))
    if not paths:  # by default: what its tasks may write, and the README
        paths = [(place, suffixes) for place in writable] + [("README.md", (".md",))]
    data = readable.get("data") or ""
    if data:
        _strings([data], "readable.data", PLACE)
        if not data.endswith("/"):
            raise EntryError("readable.data is a folder, ending in /")
    name_lists = readable.get("name_lists") or {}
    if not isinstance(name_lists, dict) or len(name_lists) > 20 or not all(
            isinstance(k, str) and isinstance(v, list) and all(isinstance(c, str) for c in v)
            for k, v in name_lists.items()):
        raise EntryError("readable.name_lists maps a gitignored CSV to the columns that hold names")
    for list_path in name_lists:
        _strings([list_path], "readable.name_lists", PLACE)
    results = raw.get("results") or "outputs/"
    _strings([results], "results", PLACE)
    if not results.endswith("/") or any(results.startswith(p) if p.endswith("/") else results == p for p in writable):
        raise EntryError("results is one gitignored folder, ending in /, outside what tasks may commit")
    if results.startswith(SCRATCH) or (data or "").startswith(SCRATCH):
        raise EntryError("scratch/ is a run's own throwaway folder, never its data or results folder")
    run = raw.get("run")
    if run is not None:
        if not isinstance(run, dict):
            raise EntryError("run must be an object (or left out: its tasks then run no scripts)")
        if run.get("interpreter", INTERPRETER) != INTERPRETER:
            raise EntryError(f"run.interpreter: only the project's own {INTERPRETER} runs in the sandbox for now")
        scripts = run.get("scripts", "scripts/*.py")
        if not isinstance(scripts, str) or not SCRIPTS.match(scripts):
            raise EntryError("run.scripts must look like scripts/*.py: one folder of the project's Python scripts")
        minutes = run.get("timeout_minutes", 15)
        if isinstance(minutes, bool) or not isinstance(minutes, int) or not 1 <= minutes <= 60:
            raise EntryError("run.timeout_minutes must be 1-60")
        if not isinstance(run.get("network", True), bool):
            raise EntryError("run.network is true or false")
        run = {"interpreter": INTERPRETER, "scripts": scripts, "timeout_minutes": minutes,
               "network": run.get("network", True)}
    node = raw.get("node")
    if node is not None:
        if not isinstance(node, dict):
            raise EntryError("node must be an object (or left out: the project has no Node part)")
        node_folder = node.get("folder") or ""
        if node_folder:
            _strings([node_folder], "node.folder", PLACE)
            if not node_folder.endswith("/"):
                raise EntryError("node.folder is the folder holding package.json, ending in /")
        node = {"folder": node_folder}
    checks = []
    for check in raw.get("checks") or []:
        if not isinstance(check, dict) or not isinstance(check.get("name"), str) or not 2 <= len(check["name"]) <= 40:
            raise EntryError("each check needs a name (2-40 characters)")
        builtin, command = check.get("builtin"), check.get("command")
        if (builtin is None) == (command is None):
            raise EntryError(f"check {check['name']!r}: either a builtin ({', '.join(BUILTIN_CHECKS)}) or a command")
        if builtin is not None and builtin not in BUILTIN_CHECKS:
            raise EntryError(f"check {check['name']!r}: builtin must be one of {', '.join(BUILTIN_CHECKS)}")
        if command is not None:
            command_words(command, run, node)  # raises EntryError for anything the sandbox won't run
        checks.append({"name": check["name"], **({"builtin": builtin} if builtin else {"command": command}),
                       "required": bool(check.get("required", True))})
    if len({c["name"] for c in checks}) != len(checks):
        raise EntryError("each check needs its own name")
    if any(c.get("builtin") == "names" for c in checks) and not name_lists:
        raise EntryError("the names check needs readable.name_lists: which gitignored lists hold the names")
    preview = raw.get("preview")
    if preview is not None:
        if not isinstance(preview, dict):
            raise EntryError("preview must be an object (or left out: no live preview)")
        static = preview.get("static")
        if not isinstance(static, str) or not static.endswith("/"):
            raise EntryError("preview.static is the folder the server serves, ending in /, like dist/ or site/")
        _strings([static], "preview.static", PLACE)
        build = preview.get("build")
        if build is not None:
            if node is None or not node_tools.is_node_command(build):
                raise EntryError("preview.build is an npm script (npm run build) and needs the entry's node settings")
            command_words(build, run, node)
        preview = {"static": static, **({"build": build} if build is not None else {})}
    network = raw.get("network")
    if network is not None and (not isinstance(network, dict) or set(network) - {"allow", "keys"}):
        raise EntryError("network holds allow (the sites its code may download from) and keys (the API keys its "
                         "scripts get)")
    allow = _sites((network or {}).get("allow"))
    keys = _keys((network or {}).get("keys"))
    if keys and not run:
        raise EntryError("network.keys: a desk without run settings runs no scripts to give a key to")
    triggers = raw.get("triggers") or []
    if not isinstance(triggers, list) or len(triggers) > 6 or not all(isinstance(t, dict) for t in triggers):
        raise EntryError("triggers is a list of at most 6 triggers (data/triggers.json's shape)")
    collaborators = raw.get("collaborators") if isinstance(raw.get("collaborators"), dict) else {}
    shares = collaborators.get("shares", "counts")
    if shares not in SHARES:
        raise EntryError(f"collaborators.shares must be one of {', '.join(SHARES)}")
    limits = raw.get("limits") if isinstance(raw.get("limits"), dict) else {}
    runs_per_day = limits.get("runs_per_day", RUNS_PER_DAY)
    usd = limits.get("usd_per_day", 3)
    model = limits.get("model") or models.desk_claude_code()  # a desk's runs use this (models.claude_code_model)
    if isinstance(runs_per_day, bool) or not isinstance(runs_per_day, int) or not 0 <= runs_per_day <= 50:
        raise EntryError("limits.runs_per_day must be 0-50")
    if isinstance(usd, bool) or not isinstance(usd, (int, float)) or not 0 <= usd <= 50:
        raise EntryError("limits.usd_per_day must be 0-50")
    if model not in MODELS:
        raise EntryError(f"limits.model must be one of {', '.join(MODELS)}")
    if raw.get("push", "never") != "never":
        raise EntryError("push: a desk never pushes (publishing always asks, and isn't built for desks)")
    author = raw.get("author") or [f"{agent_name} (Hyprtown)", f"{agent_id}@hyprtown.invalid"]
    if not (isinstance(author, list) and len(author) == 2 and all(isinstance(a, str) and 0 < len(a) < 80
                                                                   for a in author)):
        raise EntryError("author is [name, email]")
    return {
        "id": project_id, "name": name, "words": " ".join(str(raw.get("words") or f"the {name} project").split())[:60],
        "path": path.strip(), "kind": kind,
        "purpose": " ".join(str(raw.get("purpose") or "").split())[:400],
        "progress": " ".join(str(raw.get("progress") or "").split())[:400],
        "agent": {"id": agent_id, "name": agent_name, "template": str(agent.get("template") or "project"),
                  "lives": str(agent.get("lives") or "office"), "job": " ".join(str(agent.get("job") or "").split())[:800],
                  "tone": " ".join(str(agent.get("tone") or "").split())[:300],
                  "reports_to": str(agent.get("reports_to") or "genesis")},
        "contractor": agent_id, "writable": writable, "suffixes": suffixes, "never": never,
        "copy_untracked": copy_untracked,
        "readable": {"paths": tuple(paths), "not": _strings(readable.get("not"), "readable.not", PATTERN, 40),
                     "data": data, "sensitive": bool(readable.get("sensitive", False)),
                     "name_lists": {k: tuple(v) for k, v in name_lists.items()}},
        "results": results, "drops": bool(raw.get("drops", False)) and shipped, "run": run, "checks": tuple(checks),
        **({"node": node} if node is not None else {}), **({"preview": preview} if preview is not None else {}),
        **({"network": {**({"allow": allow} if allow else {}), **({"keys": keys} if keys else {})}}
           if allow or keys else {}),
        "triggers": tuple(triggers),
        "collaborators": {"takes_from": [str(x) for x in collaborators.get("takes_from") or []][:8],
                          "asks": [str(x) for x in collaborators.get("asks") or []][:8], "shares": shares},
        "limits": {"runs_per_day": runs_per_day, "usd_per_day": float(usd), "model": model},
        "auto_apply": bool(raw.get("auto_apply", True)), "push": "never", "author": (author[0], author[1]),
        "shipped": shipped,
    }


def command_words(command: object, run: dict | None, node: dict | None = None) -> list[str]:
    """A check's command as the argument list the sandbox runs with the project's venv Python (python, python3,
    pytest, or one of its scripts), or EntryError. Never a shell line: no pipes, no other programs. With the entry's
    `node` settings, npm test, npm run <script> and node <file>.js too (node_tools.check_words; DECISIONS 205): those
    return [] here, and lab_checks runs them with Node."""
    if node is not None and node_tools.is_node_command(command):
        try:
            node_tools.check_words(command)
        except node_tools.NodeRefused as error:
            raise EntryError(str(error)) from None
        return []
    if node is None and node_tools.is_node_command(command):
        raise EntryError(f"{command!r}: an npm or node check needs the entry's node settings (where package.json is)")
    if not isinstance(command, str) or not 1 <= len(command) <= 300:
        raise EntryError("a check's command is one command line, up to 300 characters")
    try:
        words = shlex.split(command)
    except ValueError:
        raise EntryError(f"{command!r} isn't one command line") from None
    if not words or any(w in ("|", "&&", ";", ">", "<", "||") or "\0" in w for w in words):
        raise EntryError(f"{command!r}: one command, no pipes or redirects")
    first = words[0]
    if first in ("python", "python3", INTERPRETER, "./" + INTERPRETER):
        return ["-B", *words[1:]]
    if first == "pytest":
        return ["-B", "-m", "pytest", "-p", "no:cacheprovider", *words[1:]]
    if run and re.match(rf"^{re.escape(run['scripts'][:-4])}[A-Za-z0-9_][A-Za-z0-9_.-]*\.py$", first):
        return ["-B", *words]
    raise EntryError(f"{command!r}: only the project's own Python (python …, pytest …, or one of its scripts) or, with "
                     "node settings, npm test, npm run <script> or node <file>.js run in the sandbox")


# ---- the registry --------------------------------------------------------------------------------------------------

_cache: dict = {"key": None, "entries": {}}


def seed_ids() -> tuple[str, ...]:
    try:
        seed = json.loads((REPO_ROOT / "data" / "world_seed.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return ()
    return tuple(record.get("id", "") for record in seed.get("contractors", []))


def shipped() -> dict[str, dict]:
    """The shipped entries, checked; a broken one stops the server (it's the repository's own file)."""
    out = {}
    for raw in _read(SHIPPED_PATH):
        entry = check_entry(raw, shipped=True)
        out[entry["id"]] = entry
    return out


def owner_path() -> Path:
    return agora_home() / OWN


def entries() -> dict[str, dict]:
    """Every desk: the shipped ones, then the owner's (each checked; one that doesn't is left out and logged). Read
    again when either file changes."""
    paths = (SHIPPED_PATH, owner_path())
    key = tuple((str(p), p.stat().st_mtime_ns if p.exists() else 0) for p in paths)
    if _cache["key"] == key:
        return _cache["entries"]
    found = shipped()
    taken_agents = {e["agent"]["id"] for e in found.values()}
    seeds = seed_ids()
    for raw in _read(owner_path()):
        try:
            entry = check_entry(raw, seed_ids=seeds)
        except EntryError as error:
            log.warning("projects.json: left out an entry (%s)", error)
            continue
        if entry["id"] in found or entry["agent"]["id"] in taken_agents:
            log.warning("projects.json: left out %s (its id or agent is already a desk's)", entry["id"])
            continue
        found[entry["id"]] = entry
        taken_agents.add(entry["agent"]["id"])
    _cache.update(key=key, entries=found)
    return found


def entry(project_id: object) -> dict | None:
    return entries().get(str(project_id or ""))


def for_agent(agent_id: object) -> dict | None:
    """The desk whose agent this is, or None."""
    return next((e for e in entries().values() if e["agent"]["id"] == agent_id), None)


def agents() -> list[str]:
    return [e["agent"]["id"] for e in entries().values()]


def talk_levels(agent_id: object) -> dict[str, str]:
    """The DESK_TALK levels a desk's agent holds beside its record's own: each at Do and tell me ("tell"), without
    charts for a desk whose data is sensitive (or one the registry no longer has)."""
    keep_charts = for_agent(agent_id) is not None and not private_agent(agent_id)
    return {capability: "tell" for capability in DESK_TALK if capability != "chart.make" or keep_charts}


def private_agent(agent_id: object) -> bool:
    """Whether an agent's work stays at its desk (counts only to others): the Lab, and any desk whose data the owner
    marked sensitive."""
    if agent_id == LAB_AGENT:
        return True
    desk = for_agent(agent_id)
    return bool(desk and desk["readable"]["sensitive"])


def private_request(approval: dict) -> bool:
    """Whether a desk's request (lab.start, lab.merge) is shown outside its desk as counts only: the Lab's (one filed
    before desks were is the Lab's), a sensitive desk's, or one whose desk is no longer listed (unknown counts as
    private)."""
    payload = approval.get("payload") if isinstance(approval.get("payload"), dict) else {}
    project = str(payload.get("project") or LAB_PROJECT)
    if project == LAB_PROJECT or private_agent(approval.get("requested_by")):
        return True
    desk = entry(project)
    return desk is None or bool(desk["readable"]["sensitive"])


def words(agent_id: object = LAB_AGENT, default: str = "your data project") -> str:
    """How the owner's project is named for this agent's work ("your data project" for the Lab)."""
    desk = for_agent(agent_id)
    return desk["words"] if desk else default


def root(desk: dict) -> Path:
    return Path(os.path.expanduser(desk["path"]))


def workspace_rules(desk: dict) -> dict:
    """The part of an entry workspace.py enforces (its PROJECTS shape)."""
    return {"path": desk["path"], "contractor": desk["agent"]["id"], "writable": desk["writable"],
            "suffixes": desk["suffixes"], "never": desk["never"], "copy_untracked": desk["copy_untracked"],
            "author": desk["author"]}


def shipped_rules() -> dict[str, dict]:
    return {project_id: workspace_rules(desk) for project_id, desk in shipped().items()}


def owner_rules(project_id: str) -> dict | None:
    desk = entries().get(project_id)
    return workspace_rules(desk) if desk and not desk["shipped"] else None


def required_checks(desk: dict | None) -> tuple[str, ...]:
    """The checks a change must have passed to apply on its own."""
    if desk is None:
        return ("Python compiles", "No private names", "Project tests", "Findings filled")
    return tuple(check["name"] for check in desk["checks"] if check["required"])


def snapshot() -> dict:
    """For the world: each desk's public facts (never its data or a finding)."""
    return {"type": "projects", "items": [
        {"id": e["id"], "name": e["name"], "kind": e["kind"], "agent_id": e["agent"]["id"], "lives": e["agent"]["lives"],
         "sensitive": e["readable"]["sensitive"], "shipped": e["shipped"], "auto_apply": e["auto_apply"]}
        for e in entries().values()]}


# ---- what an entry grants, in plain words --------------------------------------------------------------------------

def grants_text(desk: dict) -> list[str]:
    """What approving this entry lets its agent do, as the card says it (made here from the entry, never a model)."""
    lines = [f"Creates {desk['agent']['name']}, who works on {desk['words']} at {desk['path']} with your Claude Code, in a "
             "private copy on its own agora/ branch; your checkout and your own sessions there are untouched."]
    places = ", ".join(desk["writable"])
    kinds = " ".join(desk["suffixes"])
    lines.append(f"Its tasks may change only {kinds} files under {places}"
                 + (f", never {', '.join(desk['never'])}" if desk["never"] else "")
                 + "; never .git, .gitignore or a link. Nothing is ever pushed.")
    if desk["auto_apply"]:
        lines.append("A change whose required checks all pass and that stays inside those files is merged into your "
                     "checkout on its own and reported, with Undo (refused while your checkout has uncommitted work). "
                     "Code it commits that reaches the network, runs programs or evaluates code asks once (a check "
                     "of the code, not of its traffic)"
                     + (", and so does a change to its packages or npm scripts." if desk.get("node") else ".")
                     + (" Except downloads from the sites you allow ("
                        + ", ".join(desk["network"]["allow"]) + ", and their subdomains): a change whose only such "
                        "code downloads, naming only those sites, applies on its own like any other."
                        if desk.get("network", {}).get("allow") else ""))
    else:
        lines.append("Every finished change waits for you to review the exact commit.")
    run = desk["run"]
    if run:
        lines.append(f"Its tasks may run the project's own {run['scripts']} with {INTERPRETER} in a sandbox: the copy "
                     f"read-only, {desk['readable']['data'] or 'no data folder'} read-only, {desk['results']} writable, "
                     + ("the internet reachable (any site while a run works: the allowed sites are checked on the "
                        "code a change commits, not on traffic)" if run["network"] else "no network")
                     + f", nothing of your home folder; each run stopped after {run['timeout_minutes']} minutes.")
        keys = desk.get("network", {}).get("keys")
        if keys:  # DECISIONS 222
            lines.append("Its scripts get your API keys " + ", ".join(keys) + " as environment variables, from your "
                         "keyring, only in that sandbox; Claude never sees them, and the server hides them in what the "
                         "scripts print or write.")
    else:
        lines.append("Its tasks run no scripts (no run settings).")
    if desk["readable"]["sensitive"]:
        lines.append("Its runs don't search or read the web: its data is sensitive, and a search could carry a name out.")
    else:  # DECISIONS 214 (lab_tasks.web_allowed)
        lines.append("Its runs may search the web and read pages (each search and page is in the run's log), and keep "
                     f"notes and throwaway scripts in {SCRATCH}, which is never committed or applied to your checkout"
                     + ("; scratch scripts run in the same sandbox." if run else "."))
    # DESK_TALK (DECISIONS 227): the conversation verbs every desk's agent holds, none of which leaves the machine.
    lines.append("In conversation it can stop its own job when you ask, keep an eye on its work and come find you when "
                 "it's done, and ask Genesis (its runs too, when only you can decide)"
                 + ("" if desk["readable"]["sensitive"] else ", and draw charts from its project's files")
                 + "; you can lower each on the Permissions page.")
    if desk.get("node"):
        folder = desk["node"]["folder"] or "the project's root"
        lines.append(f"Its npm scripts (package.json in {folder}) run with Node in the same sandbox, never through npm or "
                     "a shell: each script must be one plain command (node, or a program of its own installed packages). "
                     "Its packages are installed from package-lock.json with npm ci, install scripts off, by npm alone in "
                     "a sandbox that has the internet and nothing of the project but package.json and its lockfile; they "
                     f"are kept in Hyprtown's records ({shown_path(node_tools.store_root(desk['id']))}), never in your "
                     "checkout, and run only offline.")
    preview = desk.get("preview")
    if preview:
        lines.append("Its live preview: the server "
                     + (f"builds it with `{preview['build']}` in that sandbox (offline) from your checkout and serves "
                        f"what it writes in {preview['static']}" if preview.get("build") else
                        f"serves {preview['static']} from your checkout")
                     + " at a local address that only this project's screen in the world opens, in a browser profile of "
                       "its own (that address and nothing else; nothing kept, no downloads).")
    checks = "; ".join(f"{c['name']} ({c.get('command') or c['builtin']}{'' if c['required'] else ', optional'})"
                       for c in desk["checks"]) or "none"
    lines.append(f"Checks every change must pass, in the sandbox without network: {checks}."
                 + (" Before its first npm or node check, its packages are installed as above." if desk.get("node")
                    else ""))
    lines.append(f"It may read in conversation: {', '.join(p for p, _ in desk['readable']['paths'])}."
                 + (" Its data names real people, so other agents and your phone get counts only."
                    if desk["readable"]["sensitive"] else ""))
    limits = desk["limits"]
    lines.append(f"Limits: {limits['runs_per_day']} Claude Code runs a day ({limits['model'].title()}), "
                 f"${limits['usd_per_day']:g} a day for its chat.")
    if desk["triggers"]:
        lines.append(f"{len(desk['triggers'])} standing trigger(s) start its own jobs while its level is Do and tell me.")
    lines.append("Sending, spending, deleting, publishing and permission changes still always ask you.")
    return lines


# ---- a rubric file as a draft entry --------------------------------------------------------------------------------

NPM_CHECK_NAMES = {"npm test": "JS tests", "npm run build": "Site builds", "npm run lint": "Lint",
                   "npm run typecheck": "Types check"}
FIELD = re.compile(r"^\s*[-*]\s+\*\*(.+?)\*\*\s*(.*)$")
BLANK = re.compile(r"^(?:|…|\.\.\.|`?~/Projects/…`?|tbd|n/?a|-)$", re.I)


def _field(fields: dict[str, str], *starts: str) -> str:
    for label, value in fields.items():
        if any(label.startswith(start) for start in starts):
            return value
    return ""


def _list(value: str) -> list[str]:
    words = [w.strip("`,; ") for w in re.split(r"[,\s]+", value.replace("`", " "))]
    return [w[:-1] if w.endswith(".") and len(w) > 1 and "." not in w[:-1] else w for w in words if w.strip(".")]


def _yes(value: str, default: bool) -> bool:
    lowered = value.lower()
    if re.search(r"\b(no|never|ask me)\b", lowered):
        return False
    if re.search(r"\byes\b", lowered):
        return True
    return default


def parse_rubric(text: str) -> dict[str, str]:
    """The rubric's filled fields: label (lowercase, without the colon) -> the value after it, defaults in italics and
    template placeholders dropped."""
    fields: dict[str, str] = {}
    for line in text.splitlines():
        if line.startswith("### Example"):
            break  # the rubric's own example isn't the project
        match = FIELD.match(line)
        if not match:
            continue
        label = re.sub(r"\s*\(.*?\)\s*", " ", match[1]).strip().rstrip(":").strip().lower()
        value = re.sub(r"^\(.*?\)\s*:?", "", match[2].strip()).strip()  # "(e.g. …):" hints after the label
        value = re.sub(r"\*[^*]*\(default\)\*|\*\(default\)\*", "", value).strip(" :")
        if " / " in value and not BLANK.match(value):
            # an unpicked choice ("code / research / …") is blank; a picked one is a single word
            value = "" if len(value.split(" / ")) > 1 and "**" not in value else value
        fields[label] = "" if BLANK.match(value) else value
    return fields


def draft_from_rubric(text: str, project_id: str) -> dict:
    """A draft entry from a filled rubric file (new_rubric()'s template), with safe defaults for what's blank.
    The draft is checked (check_entry) and goes on a card; nothing here grants anything."""
    fields = parse_rubric(text)
    name = _field(fields, "name")
    agent_name = _field(fields, "agent name") or f"{name.split()[0] if name else 'Desk'} Clerk"
    agent_name = re.sub(r"[^A-Za-z0-9' -]", "", agent_name)[:32].strip()
    kind_words = _field(fields, "kind").lower()
    kind = next((k for k in KINDS if k in kind_words), "data" if "data" in kind_words else "code")
    writable = [w if "." in w.rsplit("/", 1)[-1] or w.endswith("/") else w + "/"
                for w in _list(_field(fields, "folders and files it may write"))]
    suffixes = [s if s.startswith(".") else "." + s for s in _list(_field(fields, "file types"))]
    never = []
    for item in _list(_field(fields, "never touch")):
        never.append(item + "*" if item.endswith("/") else item)
    for item in _list(_field(fields, "anything it must never weaken")):
        never.append(item + "*" if item.endswith("/") else item)
    data = next((d if d.endswith("/") else d + "/" for d in _list(_field(fields, "data folders it may read"))), "")
    results = next((r if r.endswith("/") else r + "/" for r in _list(_field(fields, "where its results go"))), "outputs/")
    run_words = _field(fields, "how to run its code")
    scripts = next((f"{w.rsplit('/', 1)[0]}/*.py" for w in _list(run_words) if w.endswith(".py") and "/" in w),
                   "scripts/*.py")
    minutes = re.search(r"(\d+)\s*min", _field(fields, "longest a single run"))
    checks = []
    test = _field(fields, "test command").strip("`")
    other_words = _field(fields, "other checks")
    preview_words = _field(fields, "live preview")
    # A Node part (DECISIONS 205): npm or node named for running, testing, checking or the preview.
    uses_node = bool(re.search(r"\b(?:npm|node)\b", " ".join((run_words, test, other_words, preview_words))))
    if test:
        checks.append({"name": "Project tests", "command": test, "required": True})
    other = other_words.lower()
    if "compile" in other:
        checks.insert(0, {"name": "Python compiles", "builtin": "compile", "required": True})
    for command in re.findall(r"\b(npm (?:test|run [A-Za-z0-9:._-]+))", other_words):
        if command != test:
            checks.append({"name": NPM_CHECK_NAMES.get(command, command)[:40], "command": command, "required": True})
    if "filled" in other or "results table" in other:
        checks.append({"name": "Findings filled", "builtin": "findings", "required": True})
    preview = None
    built = re.search(r"\b(npm (?:test|run [A-Za-z0-9:._-]+))", preview_words)
    served = next((w for w in _list(preview_words) if w.endswith("/") and PLACE.match(w)), "")
    if served:
        preview = {"static": served, **({"build": built[1]} if built else {})}
    triggers = []
    events = _field(fields, "events").lower()
    daily = re.search(r"every (?:week)?day at (\d{1,2}):(\d{2})", events)
    if daily:
        triggers.append({"id": "daily_look", "event": "daily", "label": f"Every day at {int(daily[1]):02d}:{daily[2]}",
                         "match": {"at": f"{int(daily[1]):02d}:{daily[2]}"},
                         "job": {"title": f"Daily look at {name}"[:80],
                                 "goal": (_field(fields, "what it should do when each fires")
                                          or f"Look at where {name} stands and report what changed")[:600],
                                 "plan": ["Look at the project", "Run its checks", "Report what changed"],
                                 "deliverable": "Where the project stands, in a few lines", "work": "analysis"}})
    usd = re.search(r"\$?\s*(\d+(?:\.\d+)?)", _field(fields, "api dollars per day"))
    runs = re.search(r"(\d+)", _field(fields, "claude code runs per day"))
    model = next((m for m in MODELS if m in _field(fields, "model").lower()), models.desk_claude_code())
    shares_words = _field(fields, "what it may share").lower()
    sites = site_names(_field(fields, "sites its code may download from"))
    sensitive = _yes(_field(fields, "anything sensitive"), False)
    draft = {
        "id": project_id, "name": name, "path": _field(fields, "folder").strip("`"), "kind": kind,
        "purpose": _field(fields, "one sentence"), "progress": _field(fields, "what \"done\"", "what done"),
        "agent": {"id": re.sub(r"[^a-z0-9]+", "-", agent_name.lower()).strip("-"), "name": agent_name,
                  "template": "project",
                  "lives": "house" if "house" in _field(fields, "where it lives").lower()
                  and "office" not in _field(fields, "where it lives").lower() else "office", "job": _field(fields, "its job"), "tone": _field(fields, "personality"),
                  "reports_to": "genesis"},
        "writable": writable, "suffixes": suffixes, "never": never, "copy_untracked": [],
        "readable": {"data": data, "sensitive": sensitive, "name_lists": {}},
        "results": results,
        "run": None if uses_node and ".py" not in run_words else
        {"interpreter": INTERPRETER, "scripts": scripts, "timeout_minutes": int(minutes[1]) if minutes else 15,
         "network": _yes(_field(fields, "internet while running"), True)},
        **({"node": {"folder": ""}} if uses_node else {}), **({"preview": preview} if preview else {}),
        **({"network": {"allow": sites}} if sites else {}),
        "checks": checks, "triggers": triggers,
        "collaborators": {"takes_from": [], "asks": [],
                          "shares": "full" if "full" in shares_words else "files" if "file" in shares_words
                          else "counts"},
        "limits": {"runs_per_day": int(runs[1]) if runs else RUNS_PER_DAY, "usd_per_day": float(usd[1]) if usd else 3.0,
                   "model": model},
        "auto_apply": _yes(_field(fields, "applies its changes"), True), "push": "never",
    }
    return draft


def rubric_path(name: object) -> Path:
    """A rubric file the owner named: AGORA_HOME/projects/<id>.md (kept out of git), or docs/projects/<id>.md in a checkout.
    Only a plain file in one of those two folders; never through a link."""
    text = str(name or "").strip()
    stem = Path(text).name
    if stem.endswith(".md"):
        stem = stem[:-3]
    if not ID.match(stem) or stem in ("rubric", "readme"):
        raise EntryError("Name a rubric file as ~/.agent-agora/projects/<id>.md (lowercase id with dashes).")
    for folder in (agora_home() / "projects", RUBRICS):
        path = folder / f"{stem}.md"
        if path.is_file() and not path.is_symlink() and os.path.realpath(path).startswith(os.path.realpath(folder)):
            return path
    raise EntryError(f"There's no rubric file {stem}.md in ~/.agent-agora/projects/.")


# ---- the agent ---------------------------------------------------------------------------------------------------

def _excerpt(path: Path, limit: int) -> str:
    if not path.is_file() or path.is_symlink():
        return ""
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""
    text = re.sub(r"<!--.*?-->", "", text, flags=re.S)
    text = re.sub(r"```.*?```", "", text, flags=re.S)
    text = re.sub(r"\n{3,}", "\n\n", text).strip()
    return text[:limit].rsplit("\n", 1)[0] if len(text) > limit else text


def summary(desk: dict) -> str:
    """The project in its own words, for the persona: the start of its README and of its CLAUDE.md."""
    folder = root(desk)
    parts = []
    readme = _excerpt(folder / "README.md", README_CHARS)
    if readme:
        parts.append("From its README:\n" + readme)
    notes = _excerpt(folder / "CLAUDE.md", CLAUDE_MD_CHARS)
    if notes:
        parts.append("From its CLAUDE.md (the owner's notes for Claude Code):\n" + notes)
    return "\n\n".join(parts)


def persona(desk: dict, readme: str = "") -> str:
    """The desk agent's persona: the template, filled from the entry and the project's own README/CLAUDE.md, with the
    owner's "its job, in your words". `readme`: a new project's README, before its folder exists (project.new)."""
    template = (TEMPLATES / f"{desk['agent']['template']}.md")
    if not template.is_file():
        template = TEMPLATES / "project.md"
    text = template.read_text(encoding="utf-8")
    values = {
        "name": desk["agent"]["name"], "project": desk["name"], "path": desk["path"], "kind": desk["kind"],
        "purpose": desk["purpose"] or f"the owner's {desk['kind']} project",
        "progress": desk["progress"] or "a passing change that moves it forward, with what it shows",
        "job": desk["agent"]["job"] or f"Work on {desk['name']} as the owner asks.",
        "tone": desk["agent"]["tone"] or "plain, direct and candid",
        "writes": ", ".join(desk["writable"]), "kinds": " ".join(desk["suffixes"]),
        "never": ", ".join(desk["never"]) or "nothing beyond git's own files",
        "checks": "; ".join(c["name"] for c in desk["checks"]) or "none yet",
        "results": desk["results"],
        "sensitive": ("Its data names real people: never put a name in a committed file, and tell other agents counts "
                      "only." if desk["readable"]["sensitive"] else "Nothing in it is marked sensitive."),
        "summary": (("From its README:\n" + readme[:README_CHARS]) if readme else summary(desk))
        or "(It has no README or CLAUDE.md to quote.)",
    }
    return re.sub(r"\{(\w+)\}", lambda m: values.get(m[1], m[0]), text).strip()[:6000]


# ---- the dry run ---------------------------------------------------------------------------------------------------

async def dry_run(desk: dict, checks_factory=None) -> dict:
    """The entry's checks, run once in the sandbox against the project as it is (a detached copy of HEAD, removed
    after), for the card: {"ran", "passed", "steps", "detail"}. Never in the owner's checkout; nothing is committed."""
    from . import workspace as ws_module
    from .lab_checks import ProjectChecks
    folder = root(desk)
    if not (folder / ".git").exists():
        return {"ran": False, "passed": False, "steps": [], "detail": f"There's no git repository at {desk['path']}."}
    target = agora_home() / "worktrees" / f"dry-{desk['id']}-{secrets.token_hex(3)}"
    target.parent.mkdir(parents=True, exist_ok=True)
    try:
        head = await asyncio.to_thread(ws_module.git, folder, "rev-parse", "--verify", "HEAD^{commit}")
        await asyncio.to_thread(ws_module.git, folder, "worktree", "add", "--quiet", "--detach", str(target), head)
    except Exception as error:  # an empty repository, a locked index: the card says so
        shutil.rmtree(target, ignore_errors=True)
        return {"ran": False, "passed": False, "steps": [], "detail": f"git couldn't make a copy: {error}"[:300]}
    try:
        for place in desk["copy_untracked"]:
            source = folder / place
            if source.is_dir() and not source.is_symlink() and not (target / place).exists():
                shutil.copytree(source, target / place, symlinks=True)
        view = _DryView(folder, target, head)
        checks = (checks_factory or ProjectChecks)(folder, entry=desk)
        out = agora_home() / "projects" / "dry-runs" / desk["id"]
        result = await asyncio.wait_for(checks.run(view, out, dry=True), DRY_RUN_TIMEOUT)
        return {"ran": True, "passed": bool(result["passed"]), "steps": [
            {k: step.get(k) for k in ("name", "passed", "seconds", "summary", "excerpt")} for step in result["steps"]],
            "detail": "", "head": head[:12]}
    except asyncio.TimeoutError:
        return {"ran": False, "passed": False, "steps": [], "detail": "the dry run took too long and was stopped"}
    finally:
        await asyncio.to_thread(ws_module.remove_detached, folder, target)


class _DryView:
    """What the checks read of a task's workspace, for a detached copy with no change in it."""

    def __init__(self, repo: Path, root_path: Path, base: str):
        self.repo, self.root, self.base = repo, root_path, base

    def changes(self) -> list[str]:
        return []

    def violations(self) -> list[str]:
        return []

    def _git(self, *args: str, check: bool = True, raw: bool = False) -> str:
        from . import workspace as ws_module
        return ws_module.git(self.root, *args, check=check, raw=raw)


# ---- project.add -------------------------------------------------------------------------------------------------

def adds(charter) -> "ProjectAdds | None":
    """The ProjectAdds that handles this charter's project.add cards (the server makes one); None without one, and then
    agent.py doesn't offer add_project."""
    handler = getattr(charter, "handlers", {}).get(ADD, (None, None))[0]
    owner = getattr(handler, "__self__", None)
    return owner if isinstance(owner, ProjectAdds) else None


class ProjectAdds:
    """The project.add request: a checked entry and its dry run on a card that always waits for the owner; approving
    writes the owner's registry and creates the desk's agent."""

    def __init__(self, charter, on_approvals=None, on_added=None, fake: bool = False):
        self.charter = charter
        self.on_approvals = on_approvals
        self.on_added = on_added  # the server: make the desk's runner and tell the world
        self.fake = fake
        charter.register(ADD, self._approve, None)

    def check(self, draft: dict) -> dict:
        """The draft as an entry, checked against the registry and the charter as they are now."""
        desk = check_entry(draft, seed_ids=seed_ids())
        if desk["id"] in entries():
            raise EntryError(f"{desk['id']} is already a desk")
        if desk["agent"]["id"] in self.charter.contractors or desk["agent"]["id"] in agents():
            raise EntryError(f"there's already an agent called {desk['agent']['id']}")
        missing = [c for c in DESK_GRANTS if c not in self.charter.capabilities]
        if missing:
            raise EntryError("the charter doesn't have " + ", ".join(missing))
        folder = root(desk)
        if not (folder / ".git").exists():
            raise EntryError(f"there's no git repository at {desk['path']}")
        return desk

    async def propose(self, requester, draft: dict, asked_by: str = "", after_reading: bool = False) -> dict:
        """File the card: the exact entry, what it grants in plain words, the persona and the dry run. Always waits."""
        desk = self.check(draft)
        if any(a["status"] == "pending" and a["kind"] == ADD and a["payload"].get("entry", {}).get("id") == desk["id"]
               for a in self.charter.approvals()):
            raise EntryError(f"adding {desk['id']} is already waiting for you in Approvals")
        result = await dry_run(desk)
        payload = {"entry": stored(desk), "grants": grants_text(desk), "persona": persona(desk), "dry_run": result,
                   **({"asked_by": asked_by} if asked_by else {}), **({"after_reading": True} if after_reading else {})}
        approval = self.charter.file(ADD, requester, f"Add the project {desk['name']}, with {desk['agent']['name']} "
                                     "at a desk", payload)
        if self.on_approvals:
            await self.on_approvals()
        return approval

    def _approve(self, approval: dict) -> None:
        """The owner approved: the exact entry on the card (checked again) into AGORA_HOME/projects.json, its agent into
        the charter's created contractors with the desk's grants. Raises ProposalError when it no longer checks out."""
        from .charter import ProposalError
        payload = approval["payload"]
        try:
            desk = self.check(payload.get("entry") or {})
        except EntryError as error:
            raise ProposalError(f"Not added: {error}.") from None
        if stored(desk) != payload.get("entry"):
            raise ProposalError("Not added: the entry changed since the card was made.")
        register(self.charter, desk, str(payload.get("persona") or persona(desk)), approval["id"])
        approval["outcome"] = {"added": desk["id"], "agent": desk["agent"]["id"]}
        if self.on_added:
            self.on_added(desk["id"])


def register(charter, desk: dict, persona_text: str, approval_id: str) -> None:
    """The one writer of the owner's registry: a checked entry appended to AGORA_HOME/projects.json and its agent
    created with only the desk grants (Charter.add_desk_agent). Called only as the owner's approval of a project.add
    or project.new card is carried out."""
    items = _read(owner_path())
    items.append(stored(desk))
    write_json(owner_path(), {"projects": items})
    levels = {c: "tell" for c in DESK_GRANTS}
    levels["project.merge"] = "tell" if desk["auto_apply"] else "ask"
    charter.add_desk_agent({
        "id": desk["agent"]["id"], "name": desk["agent"]["name"], "role": f"{desk['name']} lead",
        "description": (desk["purpose"] or f"Works on {desk['name']}.")[:240],
        "persona": persona_text[:6000], "grants": levels,
        # No copy of the entry's limits: they stay in the entry, the one place they're set (budgets.py, DECISIONS 216).
        "desk": desk["id"], "approval_id": approval_id})


def stored(desk: dict) -> dict:
    """An entry as JSON stores it (lists, not tuples), without the fields check_entry derives."""
    out = json.loads(json.dumps(desk))
    for key in ("contractor", "shipped"):
        out.pop(key, None)
    return out


# ---- allowing sites and keys (DECISIONS 222) ----------------------------------------------------------------------
#
# The 14 October audit: a new site meant a card on every commit and a hand edit of projects.json to stop it, and no API
# key could reach a script, so keyed government data fell back to Wikipedia. Two presses now widen a desk: "Approve and
# allow these sites for this desk" on a merge card that asks only because of sites not on its list
# (lab_merge.sites_to_allow, LabRunner.approve_merge), and a project.access card its agent files with request_access
# (lab.py), naming sites and key names. Each is the owner raising a permission, so each is confirmed outside the game
# (outside.approval_stakes). widen() is the one writer: only an owner entry (never a shipped one), only sites and key
# names that check out, the entry checked again as a whole. A key's value never passes through here: the owner stores
# it in their keyring with desk_keys.store_command().

ACCESS = "project.access"  # the request kind: always waits for the owner, confirmed outside the game


def widen(project_id: str, sites: object = (), keys: object = ()) -> dict:
    """The owner's press: these sites into the desk's network.allow and these key names into its network.keys, in
    AGORA_HOME/projects.json. Returns {"sites": [...], "keys": [...]}, what is new. Raises EntryError when it can't."""
    sites = list(_sites(list(sites or [])))
    keys = list(_keys(list(keys or [])))
    items = _read(owner_path())
    raw = next((item for item in items if isinstance(item, dict) and item.get("id") == project_id), None)
    if raw is None:
        raise EntryError(f"{project_id} isn't one of your own desks, so its sites can't be changed here")
    network = dict(raw["network"]) if isinstance(raw.get("network"), dict) else {}
    had_sites, had_keys = list(network.get("allow") or []), list(network.get("keys") or [])
    new_sites = [site for site in sites if site not in had_sites]
    new_keys = [key for key in keys if key not in had_keys]
    if had_sites or new_sites:
        network["allow"] = had_sites + new_sites
    if had_keys or new_keys:
        network["keys"] = had_keys + new_keys
    widened = {**raw, "network": network}
    check_entry(widened, seed_ids=seed_ids())  # the whole entry again: at most MOST_SITES and MOST_KEYS, a run for keys
    if new_sites or new_keys:
        write_json(owner_path(), {"projects": [widened if item is raw else item for item in items]})
        log.info("projects.json: %s now allows %s%s (the owner's press)", project_id,
                 ", ".join(new_sites) or "no new site", (", and gets the keys " + ", ".join(new_keys)) if new_keys else "")
    return {"sites": new_sites, "keys": new_keys}


def access(charter) -> "ProjectAccess | None":
    """The ProjectAccess that handles this charter's project.access cards (the server makes one), or None."""
    handler = getattr(charter, "handlers", {}).get(ACCESS, (None, None))[0]
    owner = getattr(handler, "__self__", None)
    return owner if isinstance(owner, ProjectAccess) else None


class ProjectAccess:
    """The project.access request: a desk's agent asks for sites its code may download from and API keys its scripts
    may use; approving writes them into the desk's entry (widen). Always waits for the owner."""

    def __init__(self, charter, on_approvals=None):
        self.charter = charter
        self.on_approvals = on_approvals
        charter.register(ACCESS, self._approve, None)

    def propose(self, requester, desk: dict, sites: object, keys: object, why: object,
                after_reading: bool = False) -> dict:
        """File the card: the desk, the sites (as network.allow wants them) and key names it hasn't yet, why in the
        agent's words, and how the owner stores each key. Raises EntryError when there's nothing to ask or it can't."""
        from . import desk_keys
        if desk.get("shipped"):
            raise EntryError(f"{desk['name']} is a shipped desk; its sites are set in the code, not by a card")
        sites = sites if isinstance(sites, list) else []
        keys = keys if isinstance(keys, list) else []
        if not sites and not keys:
            raise EntryError("name at least one site (like weather.gov) or key (like NOAA_API_KEY)")
        wanted_sites = list(_sites(site_names(", ".join(str(s) for s in sites))))
        wanted_keys = list(_keys([str(k).strip() for k in keys]))
        network = desk.get("network") or {}
        allowed = network.get("allow", ())
        wanted_sites = [s for s in wanted_sites if not any(s == a or s.endswith("." + a) for a in allowed)]
        wanted_keys = [k for k in wanted_keys if k not in network.get("keys", ())]
        if not wanted_sites and not wanted_keys:
            raise EntryError("the desk already has all of those")
        if wanted_keys and not desk.get("run"):
            raise EntryError("this desk runs no scripts, so a key would reach nothing")
        if any(a["status"] == "pending" and a["kind"] == ACCESS and a["payload"].get("project") == desk["id"]
               for a in self.charter.approvals()):
            raise EntryError("a request for this desk's sites or keys already waits for the owner")
        reason = " ".join(str(why or "").split())[:400]
        if len(reason) < 8:
            raise EntryError("say why, in a sentence: what it will download or call")
        plain = []
        if wanted_sites:
            plain.append(f"Approving adds {', '.join(wanted_sites)} (and their subdomains) to the sites "
                         f"{desk['agent']['name']}'s code may download from: a change whose only network code downloads "
                         "from listed sites applies on its own, like any passing change.")
        for key in wanted_keys:
            plain.append(f"{key}: its scripts get this key as an environment variable, only in their sandbox; Claude "
                         "never sees it. Store it in your keyring from a terminal (the command asks for the key): "
                         f"`{desk_keys.store_command(desk['id'], key)}`")
        plain.append("Rejecting changes nothing.")
        payload = {"project": desk["id"], "project_name": desk["name"], "sites": wanted_sites, "keys": wanted_keys,
                   "why": reason, "plain": plain, **({"after_reading": True} if after_reading else {})}
        what = " and ".join(part for part in (", ".join(wanted_sites), ", ".join(wanted_keys)) if part)
        return self.charter.file(ACCESS, requester, f"Let {desk['agent']['name']} use {what}"[:160], payload)

    def _approve(self, approval: dict) -> None:
        """The owner approved: the card's exact sites and key names into the desk's entry (widen)."""
        from .charter import ProposalError
        payload = approval["payload"]
        try:
            added = widen(str(payload.get("project") or ""), payload.get("sites") or [], payload.get("keys") or [])
        except EntryError as error:
            raise ProposalError(f"Not changed: {error}.") from None
        approval["outcome"] = {"project": payload.get("project"), **added}


# ---- a new project from a conversation (project.new, DECISIONS 188) ------------------------------------------------
#
# A project that has no folder yet gets one from a conversation, set up inside the world. Genesis talks it through (name, what it's for, the language if it matters, what done looks like,
# anything off limits) and files one card (start_project): the exact registry entry, the folder it will make, the files
# it will write there, what the desk's agent may do, the checks with a dry run on that exact scaffold, and the desk's
# first job. Approving it is confirmed outside the game (outside.approval_stakes: it creates an agent with its own
# permissions). Then, and only then: the folder ~/Projects/<id> is made (never one that exists), the scaffold written
# and committed there, the desk registered (register()), its agent at the next free desk, and its first job started
# under the agent's own level. Nothing is pushed; nothing is written outside the new folder but Agora's own records
# (the registry, the rubric's copy, the charter's created agents); no secrets.

NEW = "project.new"  # the request kind: always waits for the owner, confirmed outside the game (outside.py)
PROJECTS_ROOT = "~/Projects"
STACKS = ("python", "node", "python+node", "other")
STACK_WORDS = {"python": ("python", "py", "pytest", "django", "flask", "fastapi"),
               "node": ("node", "javascript", "typescript", "js", "ts", "npm", "react", "next", "svelte", "vue")}
PYTHON_TESTS = "python -m unittest discover -s tests"
FIRST_JOB_PLAN = ["Read the README and the scaffold", "Lay out the project's skeleton toward the goal, with a test for "
                  "each piece", "Keep every check passing", "Say what's there now and what comes next"]


def projects_root() -> Path:
    """Where a new project's folder is made: ~/Projects, or AGORA_PROJECTS_ROOT (the tests' and the offline proof's
    throwaway folder)."""
    return Path(os.path.abspath(os.path.expanduser(os.environ.get("AGORA_PROJECTS_ROOT") or PROJECTS_ROOT)))


def shown_path(path: Path) -> str:
    try:
        return "~/" + str(Path(path).relative_to(Path.home()))
    except ValueError:
        return str(path)


def stack_of(words: object) -> str:
    """"python", "node" or "other" from the owner's words about the language ("" means Python, the default)."""
    lowered = str(words or "").lower()
    found = [stack for stack, names in STACK_WORDS.items()
             if any(re.search(rf"\b{re.escape(name)}\b", lowered) for name in names)]
    if len(found) == 2:
        return "python+node"  # a Python pipeline with a JavaScript site, say (DECISIONS 205)
    if found:
        return found[0]
    return "other" if lowered.strip() else "python"


def slug(name: str) -> str:
    out = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")[:40].strip("-")
    return out if out[:1].isalpha() else ("p-" + out)[:40].strip("-")


def _plain(value: object, limit: int) -> str:
    """One line of the owner's words, safe in a rubric line (no " / " choice, no leading parenthesis, no backticks)."""
    text = " ".join(str(value or "").replace("`", "'").split()).replace(" / ", "/")
    return text.lstrip("(").strip()[:limit]


def answers(raw: object) -> dict:
    """What Genesis gathered in conversation, checked: name, purpose, stack, done, off_limits, and the optional agent
    name, its job, whether changes apply on their own and whether the data is sensitive. EntryError says what's
    missing."""
    if not isinstance(raw, dict):
        raise EntryError("the new project must be an object")
    name = _plain(raw.get("name"), 60)
    if len(name) < 2 or not re.search(r"[A-Za-z]", name):
        raise EntryError("name is required: what the project is called (2-60 characters)")
    purpose = _plain(raw.get("purpose"), 400)
    if len(purpose) < 8:
        raise EntryError("purpose is required: what it's for, in a sentence")
    stack = raw.get("stack") if raw.get("stack") in STACKS else stack_of(raw.get("stack"))
    off = raw.get("off_limits") or []
    if isinstance(off, str):
        off = re.split(r"[,\s]+", off)
    if not isinstance(off, list):
        raise EntryError("off_limits is a list of files or folders it must never touch")
    off_limits = []
    for item in off:
        item = str(item).strip().strip("`'\"")
        if not item:
            continue
        if not PATTERN.match(item) or ".." in item.split("/") or item.startswith("/"):
            raise EntryError(f"off_limits: {item!r} isn't a plain file, folder or pattern inside the project")
        off_limits.append(item + "*" if item.endswith("/") else item)
    agent_name = re.sub(r"[^A-Za-z0-9' -]", "", _plain(raw.get("agent_name"), 32)).strip()
    return {"name": name, "purpose": purpose, "stack": stack,
            "done": _plain(raw.get("done"), 400) or "a first working version, with its checks passing",
            "off_limits": off_limits[:20], "agent_name": agent_name, "job": _plain(raw.get("job"), 600),
            "apply": raw.get("apply_on_its_own", True) is not False, "sensitive": raw.get("sensitive") is True}


def new_rubric(said: dict, folder: str) -> str:
    """The rubric's template, filled from the conversation; what wasn't said keeps the rubric's defaults."""
    stack = said["stack"]
    node_files = "`site/` `test/` `package.json` `package-lock.json`"
    writable = {"python": "`src/` `tests/` `scripts/` `docs/` `README.md` `pyproject.toml`",
                "node": f"`src/` `scripts/` `docs/` `README.md` {node_files}",
                "python+node": f"`src/` `tests/` `scripts/` `docs/` `README.md` `pyproject.toml` {node_files}",
                "other": "`docs/` `notes/` `README.md`"}[stack]
    web = ".js .mjs .cjs .ts .json .html .css .svg .geojson .csv .md"
    suffixes = {"python": ".py .md .toml .txt", "node": web, "python+node": ".py .toml .txt " + web,
                "other": ".md .txt"}[stack]
    runs = {"python": "`.venv/bin/python scripts/*.py`", "node": "`npm run …`",
            "python+node": "`.venv/bin/python scripts/*.py` and `npm run …`", "other": ""}[stack]
    tests = {"python": f"`{PYTHON_TESTS}`", "node": "`npm test`", "python+node": f"`{PYTHON_TESTS}`", "other": ""}[stack]
    others = {"python": "Python compiles", "node": "`npm run build`",
              "python+node": "Python compiles, `npm test`, `npm run build`", "other": ""}[stack]
    never = " ".join(f"`{p}`" for p in ["*.private.*", ".env*", *said["off_limits"]])
    lines = [
        f"# Project rubric: {said['name']}", "",
        "Filled by Genesis from a conversation with the owner; what wasn't said keeps the rubric's defaults.", "",
        "## 1. What it is", "",
        f"- **Name:** {said['name']}",
        f"- **Folder:** `{folder}`",
        f"- **Kind:** {'code' if stack != 'other' else 'mixed'}",
        f"- **One sentence on what it's for:** {said['purpose']}",
        f"- **What \"done\" or \"progress\" looks like:** {said['done']}", "",
        "## 2. Who works there", "",
        f"- **Agent name:** {said['agent_name']}",
        "- **Its job, in your words:** " + (said["job"] or f"Build it toward what done looks like: {said['done']}"),
        "- **Where it lives:** a desk in the office building",
        "- **Reports to:** Genesis", "",
        "## 3. What it may change on its own", "",
        f"- **Folders and files it may write:** {writable}",
        f"- **File types:** {suffixes}",
        f"- **Never touch:** {never}",
        "- **Applies its changes to your checkout on its own when checks pass?** "
        + ("yes" if said["apply"] and stack != "other" else "ask me"),
        "- **Pushes to GitHub?** never", "",
        "## 4. What it may read", "",
        f"- **Anything sensitive in there?** {'yes' if said['sensitive'] else 'no'}",
        "- **Where its results go:** `outputs/`", "",
        "## 5. Running things", "",
        f"- **How to run its code:** {runs}",
        "- **Internet while running?** yes",
        "- **Longest a single run may take:** 15 min",
        "- **Live preview:** " + ("`npm run build`, serving `dist/`" if stack in ("node", "python+node") else ""), "",
        "## 6. Checks its work must pass", "",
        f"- **Test command:** {tests}",
        f"- **Other checks:** {others}", "",
        "## 9. Limits", "",
        f"- **Claude Code runs per day:** {RUNS_PER_DAY}",
        "- **Model:** Opus",
        "- **API dollars per day:** $3", ""]
    return "\n".join(lines)


def scaffold(desk: dict, stack: str, done: str) -> dict[str, str]:
    """The files a new project starts with: a README, a .gitignore and the smallest test that passes. Made here from
    the entry, never by a model, so the card shows exactly what approving writes."""
    name, purpose = desk["name"], desk["purpose"]
    readme = [f"# {name}", "", purpose, "", f"Done looks like: {done}", ""]
    if stack == "python+node":
        files = scaffold(desk, "python", done)
        site = scaffold(desk, "node", done)
        readme += ["## Tests", "", "    python3 -m unittest discover -s tests", "    npm test", "",
                   *_SITE_README, ""]
        ignore = sorted(set(files[".gitignore"].splitlines()) | set(site[".gitignore"].splitlines()))
        files.update({k: v for k, v in site.items() if k not in ("README.md", "src/index.js", "test/smoke.test.js")})
        files[".gitignore"] = "\n".join(line for line in ignore if line) + "\n"
        readme += [f"Started in Hyprtown; {desk['agent']['name']} works on it at a desk in the office. Nothing here "
                   "is pushed anywhere unless you push it.", ""]
        return {**files, "README.md": "\n".join(readme)}
    if stack == "python":
        module = desk["id"].replace("-", "_")
        if keyword.iskeyword(module):
            module += "_"
        readme += ["## Tests", "", "    python3 -m unittest discover -s tests", ""]
        files = {
            ".gitignore": ".venv/\n__pycache__/\n*.pyc\noutputs/\nscratch/\n.env\n.env.*\n",
            "pyproject.toml": (f"[project]\nname = {json.dumps(desk['id'])}\nversion = \"0.1.0\"\n"
                               f"description = {json.dumps(purpose)}\nrequires-python = \">=3.10\"\n"),
            f"src/{module}/__init__.py": ('"""' + re.sub(r"[^A-Za-z0-9 .,:;!?()-]", "", name)
                                          + '."""\n\n__version__ = "0.1.0"\n'),
            "tests/test_smoke.py": (
                "import sys\nimport unittest\nfrom pathlib import Path\n\n"
                "sys.path.insert(0, str(Path(__file__).resolve().parent.parent / \"src\"))\n\n"
                f"import {module}  # noqa: E402\n\n\n"
                "class SmokeTest(unittest.TestCase):\n    def test_it_imports(self):\n"
                f"        self.assertEqual({module}.__version__, \"0.1.0\")\n\n\n"
                "if __name__ == \"__main__\":\n    unittest.main()\n"),
        }
    elif stack == "node":
        readme += ["## Tests", "", "    npm test", "", *_SITE_README, ""]
        title = html_text(name)
        files = {
            ".gitignore": "node_modules/\ndist/\noutputs/\nscratch/\n.env\n.env.*\n",
            "package.json": json.dumps({"name": desk["id"], "version": "0.1.0", "description": purpose,
                                        "private": True, "type": "module",
                                        "scripts": {"test": "node --test", "build": "node scripts/build.mjs"}},
                                       indent=2) + "\n",
            # npm's lockfile for a package with no dependencies yet; the server rewrites it when they change
            "package-lock.json": json.dumps({"name": desk["id"], "version": "0.1.0", "lockfileVersion": 3,
                                             "requires": True, "packages": {"": {"name": desk["id"],
                                                                                 "version": "0.1.0"}}},
                                            indent=2) + "\n",
            "src/index.js": "export const version = \"0.1.0\";\n",
            "test/smoke.test.js": ("import { test } from \"node:test\";\nimport assert from \"node:assert/strict\";\n"
                                   "import { version } from \"../src/index.js\";\n\n"
                                   "test(\"it loads\", () => {\n  assert.equal(version, \"0.1.0\");\n});\n"),
            "test/site.test.js": ("import { test } from \"node:test\";\nimport assert from \"node:assert/strict\";\n"
                                  "import { readFileSync } from \"node:fs\";\n\n"
                                  "test(\"the page loads its script\", () => {\n"
                                  "  const page = readFileSync(new URL(\"../site/index.html\", import.meta.url), \"utf8\");\n"
                                  "  assert.match(page, /<script type=\"module\" src=\"main.js\">/);\n});\n"),
            "site/index.html": ("<!doctype html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\">\n"
                                "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"
                                f"<title>{title}</title>\n<link rel=\"stylesheet\" href=\"style.css\">\n</head>\n<body>\n"
                                f"<main>\n<h1>{title}</h1>\n<p id=\"status\">Loading…</p>\n</main>\n"
                                "<script type=\"module\" src=\"main.js\"></script>\n</body>\n</html>\n"),
            "site/style.css": ("body { margin: 0; font: 18px/1.5 system-ui, sans-serif; background: #f4f2ee; "
                               "color: #1d1f21; }\nmain { max-width: 60rem; margin: 3rem auto; padding: 0 1.5rem; }\n"),
            "site/main.js": ("document.getElementById(\"status\").textContent =\n"
                             "  \"The site's skeleton is up. What it shows comes next.\";\n"),
            "scripts/build.mjs": ("// Builds the site: site/ copied as it is into dist/, which the live preview serves.\n"
                                  "// Swap in a bundler (vite build, say) when the site needs packages.\n"
                                  "// It empties dist/ rather than removing it: the preview's build writes there.\n"
                                  "import { cpSync, mkdirSync, readdirSync, rmSync } from \"node:fs\";\n\n"
                                  "mkdirSync(\"dist\", { recursive: true });\n"
                                  "for (const name of readdirSync(\"dist\")) {\n"
                                  "  rmSync(`dist/${name}`, { recursive: true, force: true });\n}\n"
                                  "cpSync(\"site\", \"dist\", { recursive: true });\n"
                                  "console.log(\"built dist/\");\n"),
        }
    else:
        files = {".gitignore": "outputs/\nscratch/\n.env\n.env.*\n", "notes/README.md": f"# Notes on {name}\n"}
    readme += [f"Started in Hyprtown; {desk['agent']['name']} works on it at a desk in the office. Nothing here is "
               "pushed anywhere unless you push it.", ""]
    return {"README.md": "\n".join(readme), **files}


_SITE_README = ["## The site", "",
                "`site/` is the web page; `npm run build` builds it into `dist/`, which Hyprtown's live preview serves "
                "on this project's screen in the world.", "", "    npm run build"]


def html_text(value: str) -> str:
    return value.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace('"', "&quot;")


def first_job(desk: dict, done: str) -> dict:
    """The desk's first job (jobs.py), as the card shows it: set the skeleton up toward the goal and report."""
    return {"title": f"Set up {desk['name']}"[:80],
            "goal": (f"Set up {desk['name']}'s skeleton toward what done looks like: {done}. What it's for: "
                     f"{desk['purpose']}")[:600],
            "plan": list(FIRST_JOB_PLAN),
            "deliverable": "The project's skeleton with its checks passing, and what comes next, in a few lines",
            "work": "code", "limits": {"runs": 2, "minutes": 60, "usd": 1.0}}


def _python() -> str:
    """The interpreter a new Python project's .venv is made from: the system's, which the desk sandbox binds as a
    file (sandbox_linux.project_command)."""
    for candidate in ("/usr/bin/python3", shutil.which("python3") or ""):
        if candidate and os.access(candidate, os.X_OK):
            return candidate
    return sys.executable


def _write_scaffold(folder: Path, files: dict[str, str], stack: str, author: tuple[str, str]) -> str:
    """The scaffold into `folder` (which must not exist yet), committed on main; a Python project also gets its own
    .venv (no pip, no network; gitignored). Returns the commit. Programs run: git and Python's venv, fixed arguments."""
    from . import workspace as ws_module
    folder.mkdir(parents=False, exist_ok=False)
    for relative, text in files.items():
        path = folder / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
    if stack in ("python", "python+node"):
        subprocess.run([_python(), "-m", "venv", "--without-pip", str(folder / ".venv")], check=True,
                       capture_output=True, timeout=120, stdin=subprocess.DEVNULL)
    ws_module.git(folder, "init", "--quiet", "--initial-branch=main")
    ws_module.git(folder, "add", "--all")
    ws_module.git(folder, "-c", f"user.name={author[0]}", "-c", f"user.email={author[1]}", "-c",
                  "commit.gpgsign=false", "commit", "--quiet", "-m", "Start the project (Hyprtown)")
    return ws_module.git(folder, "rev-parse", "HEAD")


def starts(charter) -> "ProjectStarts | None":
    """The ProjectStarts that handles this charter's project.new cards; None without one (no start_project tool)."""
    handler = getattr(charter, "handlers", {}).get(NEW, (None, None))[0]
    owner = getattr(handler, "__self__", None)
    return owner if isinstance(owner, ProjectStarts) else None


class ProjectStarts:
    """project.new: a new project from a conversation, on one card that always waits for the owner (and is confirmed
    outside the game); approving makes its folder, scaffold and commit, registers the desk and starts its first job."""

    def __init__(self, charter, on_approvals=None, on_started=None):
        self.charter = charter
        self.on_approvals = on_approvals
        self.on_started = on_started  # the server: the desk's runner, the world told, the first job started
        charter.register(NEW, self._approve, None)

    def plan(self, said: dict) -> dict:
        """Everything the card shows, from the checked answers: the entry, the folder, the files, the first job."""
        project_id = slug(said["name"])
        root_path = projects_root()
        if not root_path.is_dir() or root_path.is_symlink():
            raise EntryError(f"there's no folder {shown_path(root_path)} to make it in")
        folder = root_path / project_id
        if os.path.lexists(folder):
            raise EntryError(f"{shown_path(folder)} already exists; a new project gets a folder of its own (to add an "
                             "existing one, write its rubric and ask to add it)")
        rubric = new_rubric(said, shown_path(folder))
        draft = draft_from_rubric(rubric, project_id)
        if said["stack"] in ("node", "other"):
            draft["run"] = None  # RUN: lines run a project's Python scripts; a Node project's run as its checks
        if said["stack"] == "other":
            draft["auto_apply"] = False  # it has no checks to pass, so every change waits for the owner
        desk = check_entry(draft, seed_ids=seed_ids())
        if desk["id"] in entries() or any(root(e) == folder for e in entries().values()):
            raise EntryError(f"{desk['id']} is already a desk")
        if desk["agent"]["id"] in self.charter.contractors or desk["agent"]["id"] in agents():
            raise EntryError(f"there's already an agent called {desk['agent']['id']}; give it another name")
        missing = [c for c in DESK_GRANTS if c not in self.charter.capabilities]
        if missing:
            raise EntryError("the charter doesn't have " + ", ".join(missing))
        return {"desk": desk, "rubric": rubric, "folder": shown_path(folder), "stack": said["stack"],
                "files": scaffold(desk, said["stack"], said["done"]), "done": said["done"],
                "first_job": first_job(desk, said["done"])}

    @staticmethod
    def card_lines(plan: dict) -> list[str]:
        """What approving does, in plain words (made here, never by a model)."""
        desk = plan["desk"]
        checks = {"python": "Its checks run in the sandbox, without the network, on every change: Python compiles, "
                            f"and its tests ({PYTHON_TESTS}).",
                  "node": "Its checks run with Node in the sandbox, without the network, on every change: its tests "
                          "(npm test, Node's own runner) and its site's build (npm run build). It has no packages yet; "
                          "when it adds some, npm installs them from its lockfile (install scripts off), and that change "
                          "asks you once. Its live preview (dist/, built in the sandbox) shows on its screen.",
                  "python+node": "Its checks run in the sandbox, without the network, on every change: Python compiles, "
                                 f"its Python tests ({PYTHON_TESTS}), its JavaScript tests (npm test) and its site's "
                                 "build (npm run build). When it adds npm packages, npm installs them from its lockfile "
                                 "(install scripts off), and that change asks you once. Its live preview (dist/, built "
                                 "in the sandbox) shows on its screen.",
                  "other": "It has no checks (nothing to test yet), so every change waits for your review."}
        return [f"Makes the folder {plan['folder']} (it doesn't exist yet) and writes nothing outside it.",
                f"Writes {len(plan['files'])} files there ({', '.join(plan['files'])})"
                + (", makes its own .venv (no pip, no network; gitignored)"
                   if plan["stack"] in ("python", "python+node") else "")
                + ", and commits them on main. Nothing is pushed: it has no GitHub remote.",
                f"Adds it to your projects ({shown_path(owner_path())}) and keeps its rubric at "
                f"{shown_path(agora_home() / 'projects' / (desk['id'] + '.md'))}.",
                f"Creates {desk['agent']['name']} on its own plot, reporting to Genesis.",
                checks[plan["stack"]],
                f"Then {desk['agent']['name']} starts its first job on its own (its level is Do and tell me), and you "
                "hear the outcome: “" + plan["first_job"]["title"] + "”."]

    async def propose(self, requester, raw: object, after_reading: bool = False) -> dict:
        """File the card: the checked plan, its dry run on the exact scaffold (made in a scratch folder in Agora's
        records, removed after) and the persona. Always waits for the owner."""
        plan = self.plan(answers(raw))
        desk = plan["desk"]
        if any(a["status"] == "pending" and a["kind"] in (NEW, ADD)
               and a["payload"].get("entry", {}).get("id") == desk["id"] for a in self.charter.approvals()):
            raise EntryError(f"starting {desk['id']} is already waiting for you in Approvals")
        scratch = agora_home() / "worktrees" / f"new-{desk['id']}-{secrets.token_hex(3)}"
        scratch.parent.mkdir(parents=True, exist_ok=True)
        try:
            await asyncio.to_thread(_write_scaffold, scratch, plan["files"], plan["stack"], desk["author"])
            result = await dry_run({**desk, "path": str(scratch)})
        except (OSError, subprocess.SubprocessError) as error:
            result = {"ran": False, "passed": False, "steps": [],
                      "detail": f"the scaffold couldn't be tried: {error}"[:300]}
        finally:
            await asyncio.to_thread(shutil.rmtree, scratch, True)
        result.pop("head", None)
        payload = {"entry": stored(desk), "folder": plan["folder"], "stack": plan["stack"], "files": plan["files"],
                   "does": self.card_lines(plan), "grants": grants_text(desk),
                   "persona": persona(desk, readme=plan["files"]["README.md"]), "dry_run": result,
                   "first_job": plan["first_job"], "rubric": plan["rubric"], "done": plan["done"], "asked_by": "you",
                   **({"after_reading": True} if after_reading else {})}
        approval = self.charter.file(NEW, requester, f"Start a new project: {desk['name']}, at {plan['folder']}, with "
                                     f"{desk['agent']['name']} at a desk", payload)
        if self.on_approvals:
            await self.on_approvals()
        return approval

    def _approve(self, approval: dict) -> None:
        """The owner approved (outside the game): everything is checked again against the card, then the folder, the
        scaffold and its commit, the desk and its agent. Raises ProposalError when it no longer checks out."""
        from .charter import ProposalError
        payload = approval["payload"]
        entry = payload.get("entry") if isinstance(payload.get("entry"), dict) else {}
        try:
            said = answers({"name": entry.get("name"), "purpose": entry.get("purpose"), "stack": payload.get("stack"),
                            "done": payload.get("done")})
            desk = check_entry(entry, seed_ids=seed_ids())
            folder = projects_root() / desk["id"]
            if root(desk) != folder or desk["id"] != slug(said["name"]):
                raise EntryError("its folder isn't the new one under " + shown_path(projects_root()))
            if os.path.lexists(folder):
                raise EntryError(f"{shown_path(folder)} exists now")
            if desk["id"] in entries() or desk["agent"]["id"] in self.charter.contractors or \
                    desk["agent"]["id"] in agents():
                raise EntryError(f"{desk['id']} or its agent is already here")
            files = scaffold(desk, said["stack"], said["done"])
        except EntryError as error:
            raise ProposalError(f"Not started: {error}.") from None
        if stored(desk) != entry or files != payload.get("files"):
            raise ProposalError("Not started: the entry or its files changed since the card was made.")
        try:
            head = _write_scaffold(folder, files, said["stack"], desk["author"])
        except FileExistsError:
            raise ProposalError(f"Not started: {shown_path(folder)} exists now.") from None
        except (OSError, subprocess.SubprocessError) as error:
            shutil.rmtree(folder, ignore_errors=True)  # only what this approval just made
            raise ProposalError(f"Not started: the folder couldn't be set up ({error}).") from None
        rubric_copy = agora_home() / "projects" / f"{desk['id']}.md"
        rubric_copy.parent.mkdir(parents=True, exist_ok=True)
        if not os.path.lexists(rubric_copy):
            rubric_copy.write_text(str(payload.get("rubric") or ""), encoding="utf-8")
        register(self.charter, desk, str(payload.get("persona") or persona(desk)), approval["id"])
        approval["outcome"] = {"added": desk["id"], "agent": desk["agent"]["id"], "folder": shown_path(folder),
                               "commit": head[:12]}
        if self.on_started:
            self.on_started(desk["id"], dict(payload.get("first_job") or first_job(desk, said["done"])))
