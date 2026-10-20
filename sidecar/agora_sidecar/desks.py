"""The project desks the world shows and the desk agents read (Stage 6, DECISIONS 176): one per entry in the project
registry (projects.py). The Lab is the first desk and keeps its own building, screens and board (lab.py); every other
desk is a ProjectDesk here: its project read from its own files (the newest commits, its README's title), the desk
agent's latest run with its last checks, and its job's live line, all from records, never a model's words.

    server -> client  {"type": "desks", "items": [{id, name, kind, agent_id, lives, lab, present, sensitive, path,
                       commits: [{sha, at, subject}], checks: {passed, at, steps: [{name, passed}]} | null,
                       run: {id, status, lead_state, lead_detail} | null, job: {id, state, line} | null,
                       preview: {url, profile, state, detail, commit, built} | null}]}

`preview` (previews.py, DECISIONS 205): where the desk's live preview is and how its build stands (idle until a screen
asks for it, building, ready, failed, empty), for a building's screen to open `url` in the browser profile `profile`;
null when the entry names no preview. The url carries this server run's key: the message goes only to an authenticated
world.

The desk's screen is the owner's own view of their project (as the Lab's screens are), so it shows commit subjects and
the job's line; what crosses to other agents and the phone from a sensitive desk is counts only
(projects.private_agent).
"""
from __future__ import annotations

import asyncio
import contextlib
import logging
from functools import partial
from pathlib import Path
from typing import Awaitable, Callable

from . import lab as lab_module
from . import projects
from . import workspace as ws_module

log = logging.getLogger("agora")

TICK = 30.0
MAX_READ_CHARS = 60_000


class ProjectDesk:
    """One added project's desk: what its agent reads in conversation and what the world's desk screen shows."""

    def __init__(self, charter, project_id: str, runs=None, tasks=None):
        self.charter = charter
        self.project_id = project_id
        self.runs = runs
        self.tasks = tasks  # lab_tasks.ProjectRunners (proposing a task goes to this desk's runner)
        self.data: dict = {}
        self.fake = False

    @property
    def entry(self) -> dict | None:
        return projects.entry(self.project_id)

    @property
    def agent_id(self) -> str:
        return (self.entry or {}).get("agent", {}).get("id", "")

    def present(self) -> bool:
        return self.entry is not None and self.charter.get(self.agent_id) is not None

    def root(self) -> Path:
        return projects.root(self.entry) if self.entry else Path("/nonexistent")

    def load(self) -> bool:
        root = self.root()
        data = {"exists": (root / ".git").exists(),
                "commits": lab_module.commits(root, 6) if (root / ".git").exists() else []}
        changed = data != self.data
        self.data = data
        return changed

    def latest_run(self) -> dict:
        if self.runs is None:
            return {}
        mine = [r for r in self.runs.snapshots.values() if r.get("contractor_id") == self.agent_id
                and r.get("source") == "lab" and r.get("project") == self.project_id]
        return max(mine, key=lambda r: r.get("started_at", ""), default={})

    def last_checks(self) -> dict | None:
        if self.runs is None:
            return None
        checked = [r for r in self.runs.snapshots.values() if r.get("contractor_id") == self.agent_id
                   and r.get("project") == self.project_id and isinstance(r.get("checks"), dict)]
        if not checked:
            return None
        run = max(checked, key=lambda r: r.get("updated_at") or r.get("started_at", ""))
        checks = run["checks"]
        return {"passed": bool(checks.get("passed")), "fake": bool(checks.get("fake")), "run_id": run.get("id", ""),
                "at": run.get("updated_at") or run.get("finished_at") or run.get("started_at", ""),
                "steps": [{"name": str(s.get("name", "")), "passed": bool(s.get("passed"))}
                          for s in checks.get("steps", []) if isinstance(s, dict)][:8]}

    def context_line(self) -> str:
        entry = self.entry
        if entry is None or not self.present():
            return ""
        if not self.data:
            self.load()
        run = self.latest_run()
        checks = self.last_checks()
        return (f"The project ({entry['name']}, {lab_module.shown_path(self.root())}): "
                + ("its folder isn't a git repository right now. " if not self.data.get("exists") else
                   f"{len(self.data.get('commits', []))} recent commits read. ")
                + (f"Your latest task ({run.get('id')}) is {run.get('status')}. " if run else "No task yet. ")
                + (f"Its last checks {'passed' if checks['passed'] else 'did not all pass'}." if checks else "")).strip()

    def status_text(self) -> str:
        entry = self.entry
        if entry is None:
            return "This desk isn't in the project registry any more."
        self.load()
        root = self.root()
        if not self.data.get("exists"):
            return f"There's no git repository at {lab_module.shown_path(root)}."
        lines = [f"{entry['name']} at {lab_module.shown_path(root)}.",
                 "Your tasks may change: " + ", ".join(entry["writable"]) + f" ({' '.join(entry['suffixes'])})"
                 + (f"; never {', '.join(entry['never'])}" if entry["never"] else "") + ".",
                 "Checks every change must pass: " + ("; ".join(c["name"] for c in entry["checks"]) or "none") + "."]
        for commit in self.data.get("commits", [])[:5]:
            lines.append(f"Commit {commit['sha']} {commit['at'][:16]}: {commit['subject']}")
        checks = self.last_checks()
        if checks:
            lines.append("Last checks: " + ", ".join(f"{s['name']} {'passed' if s['passed'] else 'failed'}"
                                                     for s in checks["steps"]) + ".")
        run = self.latest_run()
        if run:
            lines.append(f"Your latest task: “{run.get('title', '')}” ({run.get('id')}), {run.get('status')}"
                         + (f": {str(run.get('detail', ''))[:200]}" if run.get("detail") else "") + ".")
        return "\n".join(lines)

    def read_file(self, path: object) -> str:
        entry = self.entry
        relative = ws_module.normalise(path)
        if entry is None:
            raise ws_module.PolicyError("This desk isn't in the project registry any more.")
        from fnmatch import fnmatch
        allowed = any((relative.startswith(place) if place.endswith("/") else relative == place)
                      and relative.endswith(tuple(kinds)) for place, kinds in entry["readable"]["paths"])
        if not allowed or any(fnmatch(relative, pattern) for pattern in (*entry["never"], *entry["readable"]["not"])) \
                or any(part.startswith(".git") for part in relative.split("/")):
            raise ws_module.PolicyError(
                f"Not readable here: {relative}. You can read "
                + ", ".join(place for place, _kinds in entry["readable"]["paths"]) + ".")
        text = lab_module.read_text(self.root(), relative, lab_module.MAX_FILE)
        if text is None:
            raise ws_module.PolicyError(f"No such file: {relative}")
        if len(text) > MAX_READ_CHARS:
            text = text[:MAX_READ_CHARS] + f"\n… cut at {MAX_READ_CHARS} characters."
        return text


class Desks:
    """Every desk: the Lab's (lab.LabDesk) and one ProjectDesk per added project; what the agent code asks of "the
    Lab" goes to the asking agent's own desk."""

    def __init__(self, charter, lab_desk, tasks=None, runs=None, broadcast: Callable[[dict], Awaitable[None]] | None
                 = None, jobs=None):
        self.charter = charter
        self.lab = lab_desk
        self.tasks = tasks
        self.runs = runs
        self.broadcast_fn = broadcast
        self.jobs = jobs
        self.desks: dict[str, ProjectDesk] = {}
        self.ticker: asyncio.Task | None = None
        self.last: dict = {}
        self.previews = None  # previews.Previews, set by the server: each desk's live preview (DECISIONS 205)

    @property
    def fake(self) -> bool:
        return getattr(self.lab, "fake", False)

    def desk(self, project_id: str) -> ProjectDesk:
        if project_id not in self.desks:
            self.desks[project_id] = ProjectDesk(self.charter, project_id, runs=self.runs, tasks=self.tasks)
        return self.desks[project_id]

    def for_contractor(self, contractor):
        """The asking agent's own desk: the Lab's for the Lab lead, its ProjectDesk for a desk's agent, else None."""
        if contractor is None:
            return None
        if contractor.id == lab_module.LAB:
            return self.lab
        entry = projects.for_agent(contractor.id)
        if entry is None or entry["id"] == lab_module.PROJECT_ID:
            return None
        return self.desk(entry["id"])

    def context_line(self) -> str:
        return self.lab.context_line() if self.lab else ""

    def context_line_for(self, contractor) -> str:
        desk = self.for_contractor(contractor)
        return desk.context_line() if desk is not None else ""

    def line_for(self, contractor) -> Callable[[], str]:
        return partial(self.context_line_for, contractor)

    def job_for(self, agent_id: str) -> dict | None:
        if self.jobs is None:
            return None
        live = [j for j in getattr(self.jobs, "items", []) if j.get("agent_id") == agent_id]
        if not live:
            return None
        job = max(live, key=lambda j: j.get("created_at", ""))
        return {"id": job.get("id", ""), "state": job.get("state", ""), "line": str(job.get("line", ""))[:200]}

    def snapshot(self) -> dict:
        """The world's desks message: the Lab first, then each added project, from records."""
        items = []
        for entry in projects.entries().values():
            agent_id = entry["agent"]["id"]
            is_lab = entry["id"] == lab_module.PROJECT_ID
            item = {"id": entry["id"], "name": entry["name"], "kind": entry["kind"], "agent_id": agent_id,
                    "lives": entry["agent"]["lives"], "lab": is_lab, "sensitive": entry["readable"]["sensitive"],
                    "present": self.charter.get(agent_id) is not None, "job": self.job_for(agent_id)}
            if is_lab:
                data = getattr(self.lab, "data", {}) or {}
                run = self.lab.latest_run() if self.lab else {}
                item.update(path=lab_module.shown_path(self.lab.root()) if self.lab else entry["path"],
                            commits=[{k: c.get(k) for k in ("sha", "at", "subject")}
                                     for c in data.get("commits", [])[:4]],
                            checks=None, run={k: run.get(k) for k in ("id", "status", "lead_state", "lead_detail")
                                              if k in run} or None)
            else:
                desk = self.desk(entry["id"])
                if not desk.data:
                    desk.load()
                run = desk.latest_run()
                item.update(path=lab_module.shown_path(desk.root()),
                            commits=[{k: c.get(k) for k in ("sha", "at", "subject")}
                                     for c in desk.data.get("commits", [])[:4]],
                            checks=desk.last_checks(),
                            run={k: run.get(k) for k in ("id", "status", "lead_state", "lead_detail") if k in run}
                            or None,
                            preview=self.previews.field(entry) if self.previews is not None else None)
            items.append(item)
        return {"type": "desks", "items": items}

    async def broadcast(self) -> None:
        if self.broadcast_fn is None:
            return
        snapshot = await asyncio.to_thread(self.snapshot)
        if snapshot != self.last:
            self.last = snapshot
            await self.broadcast_fn(snapshot)

    def observe(self, run: dict, event: dict) -> None:
        """A desk run's events reach the desk's screen, from the records only."""
        if run.get("source") == "lab" and self.broadcast_fn is not None and event.get("type") in (
                "run.started", "lead.state", "run.checks", "run.review", "run.merge", "run.finished"):
            with contextlib.suppress(RuntimeError):
                asyncio.get_running_loop().create_task(self.broadcast())

    def job_changed(self, _job: dict) -> None:
        with contextlib.suppress(RuntimeError):
            asyncio.get_running_loop().create_task(self.broadcast())

    def start(self) -> None:
        if self.ticker is None or self.ticker.done():
            self.ticker = asyncio.get_running_loop().create_task(self._tick_forever())

    async def stop(self) -> None:
        if self.ticker is not None and not self.ticker.done():
            self.ticker.cancel()
            with contextlib.suppress(BaseException):
                await self.ticker

    async def _tick_forever(self) -> None:
        await asyncio.sleep(5.0)
        while True:
            try:
                for project_id in list(projects.entries()):
                    if project_id != lab_module.PROJECT_ID:
                        await asyncio.to_thread(self.desk(project_id).load)
                if self.previews is not None:
                    await self.previews.refresh()  # a preview in use is built again when its commit changed
                await self.broadcast()
            except Exception:
                log.exception("the desks' look at their projects failed")
            await asyncio.sleep(TICK)
