"""The checks for a Project Lab task (DECISIONS 148): what suits a data project, which has no Godot world to bake.

1. "Python compiles": every .py file the change adds or edits is compiled (never run) by Python in the sandbox
   (sandbox.py: no network, no home folder, nothing else on the computer; it writes nothing, not even bytecode).
2. "No private names": the project's own rule (its CLAUDE.md) is that committed files don't name private individuals;
   the names live in its gitignored lists (outputs/). Every line the change adds to a committed file is checked
   against the names in those lists; a hit is reported by file and line (and which list), and the task goes back to
   fix it. Read by the Agora server, never in the sandbox, and the names never reach the review.
3. "Project tests": when the project has tests (tests/test_*.py), they run in the sandbox with unittest, reading the
   project's own virtual environment's packages; without tests the step says so and passes.
4. "Findings filled" (DECISIONS 158): a write-up the change adds or edits under findings/ is the result of an
   analysis, and the task can run its scripts on the real data (lab_tasks.py, RUN:), so it may not hand over an
   empty results table or a placeholder ("to fill", "TBD", "TODO"). Reported by file and line, never the text.
Steps 1 and 3 run Python, never Godot, so they need only the sandbox itself (sandbox.isolates: once they asked for
Godot too and never ran on a server whose PATH lacked it). Where the sandbox can't run, they say they did not run
and the checks fail: nothing runs unsandboxed.

Another project desk (projects.py, DECISIONS 176) lists its own checks in its entry: any of these four by name
("compile", "names" with its own name lists, "unittest", "findings"), and "command" checks: one command line run with
the project's own venv Python (python …, pytest …, or one of its scripts) in the desk's sandbox
(sandbox_linux.project_command: the copy read-only, its data read-only, no results folder, no network, nothing of the
home folder). The same checks run once as the dry run on a project.add card. With the entry's node settings
(DECISIONS 205), npm test, npm run <script> and node <file>.js too, with Node in sandbox_linux.node_command's sandbox
(node_tools.py), after a "Node packages" step that installs its packages from its lockfile.

A test step that fails ("unittest", a command or a Node check) is compared with the same check on the change's base
commit, run once per base commit in a throwaway copy and kept (checks.load_base): when every test that fails now failed
there too, it is "already failing on main" and doesn't block the change (DECISIONS 217). The other checks look only at
what the change adds, so they have nothing on main to compare.
"""
from __future__ import annotations

import asyncio
import csv
import io
import os
import re
import shutil
import sys
from pathlib import Path

from . import node_tools, sandbox
from .checks import load_base, mark_on_main, ok, save_base
from .store import agora_home, log
from .workspace import DIFF_ADDED, added_lines, git, remove_detached

PYTHON = shutil.which("python3") or sys.executable
COMPILE = ("import sys\nfor path in sys.argv[1:]:\n    with open(path, encoding='utf-8') as handle:\n"
           "        compile(handle.read(), path, 'exec')\nprint('COMPILED', len(sys.argv) - 1)\n")
# The project's gitignored lists that name people, and the columns that hold the names.
NAME_SOURCES = {
    "outputs/names.csv": ("name",),
}
COMPILE_TIMEOUT = 60.0
TESTS_TIMEOUT = 300.0
MIN_NAME = 8  # shorter strings ("A B") would match ordinary words
# Words that mark a result as not filled in yet ("Fill the table" in a Next section is a plan, not a placeholder).
PLACEHOLDER = re.compile(r"\bto (?:be )?fill(?:ed)?\b|\bTBD\b|\bTODO\b|\[(?:fill|tk)\]", re.I)
EMPTY_CELL = re.compile(r"^(?:|\?+|…|\.\.\.|tbd|todo|tk|xx+|_+)$", re.I)
SEPARATOR = re.compile(r"^\|?\s*:?-{3,}:?\s*(?:\|\s*:?-{3,}:?\s*)*\|?$")
# A failed test as unittest ("FAIL: test_x (pkg.Class.test_x)"), pytest ("FAILED tests/x.py::test_y - …") and Node's
# test runner ("not ok 3 - name") name it.
FAILED_TEST = re.compile(r"^\s*(?:(?:FAIL|ERROR): (.+)|(?:FAILED|ERROR) (\S+)|not ok \d+ - (.+))", re.M)


def names(root: Path, sources: dict | None = None) -> list[tuple[re.Pattern, str]]:
    """(pattern, which list) for every name of two words or more in the project's name lists (the Lab's NAME_SOURCES,
    or a desk's readable.name_lists)."""
    found: dict[str, str] = {}
    for relative, columns in (NAME_SOURCES if sources is None else sources).items():
        path = root / relative
        if not path.is_file() or path.is_symlink() or path.stat().st_size > 5_000_000:
            continue
        for row in csv.DictReader(io.StringIO(path.read_text(encoding="utf-8", errors="replace"))):
            for column in columns:
                value = " ".join(str(row.get(column) or "").split())
                if len(value) >= MIN_NAME and " " in value and not value.lower().startswith(("not ", "no ")):
                    found.setdefault(value.lower(), relative)
    return [(re.compile(r"(?<!\w)" + re.escape(name) + r"(?!\w)", re.I), source) for name, source in found.items()]


def name_hits(workspace, source_root: Path, sources: dict | None = None) -> list[str]:
    """Lines the change adds to committed files that name someone in the project's lists, as 'file:line (list)'."""
    patterns = names(source_root, sources)
    if not patterns:
        return []
    added: dict[str, list[tuple[int, str]]] = {}
    diff = workspace._git(*DIFF_ADDED, workspace.base, raw=True)
    path, line_no = None, 0
    for line in diff.splitlines():
        if line.startswith("+++ "):
            path = line[6:] if line.startswith("+++ b/") else None
        elif line.startswith("@@"):
            match = re.search(r"\+(\d+)", line)
            line_no = int(match[1]) if match else 0
        elif path and line.startswith("+"):
            added.setdefault(path, []).append((line_no, line[1:]))
            line_no += 1
    untracked = workspace._git("ls-files", "--others", "--exclude-standard", "-z", raw=True)
    for relative in filter(None, untracked.split("\0")):
        target = workspace.root / relative
        if target.is_file() and not target.is_symlink() and target.stat().st_size < 2_000_000:
            added[relative] = list(enumerate(target.read_text(encoding="utf-8", errors="replace").splitlines(), 1))
    hits = []
    for relative, lines in added.items():
        for number, text in lines:
            for pattern, source in patterns:
                if pattern.search(text):
                    hits.append(f"{relative}:{number} names someone listed in {source}")
                    break
    return hits[:40]


def cells(line: str) -> list[str]:
    inner = line.strip()
    inner = inner[1:] if inner.startswith("|") else inner
    inner = inner[:-1] if inner.endswith("|") else inner
    return [cell.strip().strip("*_` ") for cell in inner.split("|")]


def unfilled(text: str) -> list[int]:
    """Line numbers in a write-up holding a result not filled in: a table row (below the table's --- line) of more
    than one cell with over half of them empty or a placeholder, or a placeholder phrase outside code."""
    found: list[int] = []
    in_table = in_code = False
    for number, line in enumerate(text.splitlines(), 1):
        stripped = line.strip()
        if stripped.startswith("```"):
            in_code = not in_code
            continue
        if in_code:
            continue
        if stripped.startswith("|"):
            if SEPARATOR.match(stripped):
                in_table = True
                continue
            row = cells(stripped)
            if in_table and len(row) > 1 and sum(1 for cell in row if EMPTY_CELL.match(cell)) * 2 > len(row):
                found.append(number)
                continue
        else:
            in_table = False
        if PLACEHOLDER.search(re.sub(r"`[^`]*`", "", line)):
            found.append(number)
    return found


def findings_problems(workspace) -> list[str]:
    """Write-ups the change adds or edits under findings/ that still hold an empty result, as 'file: lines …'."""
    problems: list[str] = []
    for relative in workspace.changes():
        target = workspace.root / relative
        if not (relative.startswith("findings/") and relative.endswith(".md")) or not target.is_file() \
                or target.is_symlink():
            continue
        lines = unfilled(target.read_text(encoding="utf-8", errors="replace"))
        if lines:
            shown = ", ".join(str(n) for n in lines[:8]) + (" …" if len(lines) > 8 else "")
            problems.append(f"{relative}: line{'s' if len(lines) != 1 else ''} {shown}")
    return problems


class ProjectChecks:
    """A project's checks on a task's worktree: the Lab's four, or a desk's own list (projects.py, DECISIONS 176): each
    a named builtin ("compile", "names", "unittest", "findings") or a "command" run with the project's venv Python in
    the desk's sandbox without the network (sandbox_linux.project_command)."""

    def __init__(self, source_root: Path | None = None, entry: dict | None = None):
        self.source_root = source_root  # the owner's checkout, whose gitignored lists hold the names
        self.entry = entry  # the desk; None: the Lab's four checks, as they always were

    @property
    def checks(self) -> tuple[dict, ...]:
        if self.entry is not None:
            return tuple(self.entry["checks"])
        return tuple({"name": name, "builtin": builtin, "required": True} for name, builtin in LAB_CHECKS)

    @property
    def label(self) -> str:
        if self.entry is None:
            return LAB_LABEL
        return ", ".join(check["name"] for check in self.checks) + " (sandboxed)"

    async def run(self, workspace, out: Path, dry: bool = False) -> dict:
        steps = await self.steps(workspace, out, dry)
        violations = workspace.violations()
        failed = [each["name"] for each in steps if not each["passed"] and each.get("signature")]
        if failed and not dry and not violations:
            base = await self.base(workspace, out, failed)
            for each in steps:
                mark_on_main(each, base.get(each["name"]), str(workspace.base))
        for each in steps:
            each.pop("signature", None)
        return {"ran": True, "passed": all(ok(s) for s in steps) and not violations, "steps": steps,
                "violations": violations,
                **({"base": str(workspace.base)[:12]} if any(s.get("on_main") for s in steps) else {})}

    async def base(self, workspace, out: Path, names: list[str]) -> dict:
        """The base commit's results for these checks ({"passed", "signature"} by name): kept, or run once in a
        throwaway copy of it (with the project's untracked folders, as a task's copy has them) and kept. What it has
        when the base can't be checked: those failures then count as the change's, as they always did."""
        key, sha = (self.entry or {}).get("id") or "lab", str(workspace.base or "")
        records = load_base(key, sha) if sha else {}
        missing = [name for name in names if name not in records]
        if not sha or not missing:
            return records
        from .projects import _DryView
        target = agora_home() / "worktrees" / f"base-{key}-{sha[:12]}-{os.urandom(3).hex()}"  # two runs at once
        try:
            await asyncio.to_thread(remove_detached, workspace.repo, target)
            await asyncio.to_thread(git, workspace.repo, "worktree", "add", "--quiet", "--detach", str(target), sha)
            for place in (getattr(workspace, "entry", None) or {}).get("copy_untracked", ()):
                source = workspace.repo / place
                if source.is_dir() and not source.is_symlink() and not (target / place).exists():
                    await asyncio.to_thread(shutil.copytree, source, target / place, symlinks=True)
            ran = await self.steps(_DryView(workspace.repo, target, sha), out / "base", dry=True, only=set(missing))
        except Exception as error:
            log.warning("couldn't check the base commit %s of %s: %s", sha[:12], key, error)
            return records
        finally:
            await asyncio.to_thread(remove_detached, workspace.repo, target)
        records.update({each["name"]: {"passed": bool(each["passed"]), "signature": each.get("signature")}
                        for each in ran})
        await asyncio.to_thread(save_base, key, sha, records)
        return records

    async def steps(self, workspace, out: Path, dry: bool = False, only: set[str] | None = None) -> list[dict]:
        """Each check's step, in order (`only`: just these, by name); a failed test step carries the tests it named."""
        out.mkdir(parents=True, exist_ok=True)
        steps: list[dict] = []
        changes = workspace.changes()
        sources = self.entry["readable"]["name_lists"] if self.entry is not None else None
        packages = None  # the project's npm packages, installed once a Node check needs them (node_tools.install)
        for check in self.checks:
            if only is not None and check["name"] not in only:
                continue
            builtin = check.get("builtin")
            if builtin == "compile":
                steps.append(await self.compile_step(workspace, changes, out, check["name"]))
            elif builtin == "names":
                hits = name_hits(workspace, Path(self.source_root or workspace.repo), sources)
                steps.append(step(check["name"], not hits, 0.0,
                                  "no line the change adds names anyone in the project's lists" if not hits else
                                  f"{len(hits)} line{'s' if len(hits) != 1 else ''} name someone in the project's "
                                  "lists; committed files may not name private individuals (the project's CLAUDE.md)",
                                  "\n".join(hits)))
            elif builtin == "unittest":
                steps.append(await self.unittest_step(workspace, out, check["name"]))
            elif builtin == "findings":
                empty = findings_problems(workspace)
                steps.append(step(check["name"], not empty, 0.0,
                                  "no write-up the change touches has an empty result" if not empty else
                                  f"{len(empty)} write-up{'s' if len(empty) != 1 else ''} the change touches still "
                                  f"{'hold' if len(empty) != 1 else 'holds'} an empty results table or a placeholder: "
                                  "RUN: the scripts and fill in the real numbers (counts and rates only in "
                                  "committed files)", "\n".join(empty)))
            elif node_tools.is_node_command(check["command"]) and (self.entry or {}).get("node") is not None:
                if packages is None:
                    packages = await self.packages(workspace, out, write_lock=not dry)
                    steps.append(packages["step"])
                steps.append(await self.node_step(workspace, check, out, packages))
            else:
                steps.append(await self.command_step(workspace, check, out))
        return steps

    async def compile_step(self, workspace, changes: list[str], out: Path, name: str) -> dict:
        python_files = [c for c in changes if c.endswith(".py") and (workspace.root / c).is_file()
                        and not (workspace.root / c).is_symlink()]
        if not python_files:
            return step(name, True, 0.0, "no Python files changed")
        if not sandbox.isolates():
            return step(name, False, 0.0, "did not run: the checks need " + sandbox.missing())
        result = await sandbox.run([PYTHON, "-B", "-c", COMPILE, *python_files], cwd=workspace.root, out=out,
                                   name="compile", writable=[], readable=[workspace.root],
                                   timeout=COMPILE_TIMEOUT, extra_env={"PYTHONDONTWRITEBYTECODE": "1"})
        passed = result.code == 0 and not result.timed_out
        return step(name, passed, result.seconds,
                    f"{len(python_files)} file{'s' if len(python_files) != 1 else ''} compiled" if passed
                    else "timed out" if result.timed_out else "a file doesn't compile",
                    "" if passed else excerpt(result.output))

    async def unittest_step(self, workspace, out: Path, name: str) -> dict:
        tests = sorted((workspace.root / "tests").glob("test_*.py")) if (workspace.root / "tests").is_dir() else []
        if not tests:
            return step(name, True, 0.0, "the project has no tests yet")
        if not sandbox.isolates():
            return step(name, False, 0.0, "did not run: the checks need " + sandbox.missing())
        source = Path(self.source_root or workspace.repo)
        packages = sorted((source / ".venv" / "lib").glob("python3*/site-packages"))
        result = await sandbox.run([PYTHON, "-B", "-m", "unittest", "discover", "-s", "tests"], cwd=workspace.root,
                                   out=out, name="tests", writable=[], readable=[workspace.root, *packages],
                                   timeout=TESTS_TIMEOUT,
                                   extra_env={"PYTHONDONTWRITEBYTECODE": "1",
                                              **({"PYTHONPATH": str(packages[0])} if packages else {})})
        passed = result.code == 0 and not result.timed_out
        ran = re.search(r"Ran (\d+) tests?", result.output)
        return {**step(name, passed, result.seconds,
                       (f"{ran[1] if ran else '?'} tests passed" if passed else
                        "timed out" if result.timed_out else "tests failed"),
                       "" if passed else excerpt(result.output)),
                "signature": None if passed else failing_tests(result)}

    async def command_step(self, workspace, check: dict, out: Path) -> dict:
        """A desk's own check command (projects.command_words: the project's venv Python, pytest or one of its
        scripts), in the desk's sandbox: the copy read-only, its data read-only, no results folder, no network, nothing
        of the home folder. Never unsandboxed: where bubblewrap can't run, the step says it did not run and fails."""
        from . import projects, sandbox_linux
        name = check["name"]
        if not sys.platform.startswith("linux"):
            return step(name, False, 0.0, "did not run: a project's own check commands run only in bubblewrap's "
                                          "sandbox (Linux)")
        problem = sandbox_linux.problem()
        if problem:
            return step(name, False, 0.0, f"did not run: the sandbox can't run here ({problem})")
        source = Path(self.source_root or workspace.repo)
        venv = source / ".venv"
        if not (venv / "bin" / "python").exists() or venv.is_symlink():
            return step(name, False, 0.0, "did not run: the project has no .venv, so there is no Python to run it with")
        try:
            words = projects.command_words(check["command"], (self.entry or {}).get("run"))
        except projects.EntryError as error:
            return step(name, False, 0.0, f"did not run: {error}")
        root = workspace.root
        data_at = ((self.entry or {}).get("readable", {}).get("data") or "").strip("/")
        data = source / data_at if data_at and (source / data_at).is_dir() and not (source / data_at).is_symlink() \
            else None
        (root / ".venv").mkdir(exist_ok=True)  # the mount points: empty, so never part of a change
        if data is not None:
            (root / data_at).mkdir(parents=True, exist_ok=True)
        try:
            command = sandbox_linux.project_command([str(root / ".venv" / "bin" / "python"), *words], worktree=root,
                                                    venv=venv, env=dict(os.environ), data=data,
                                                    data_at=data_at or "data", results=None, network=False)
        except ValueError as error:
            return step(name, False, 0.0, f"did not run: {error}")
        result = await sandbox._supervise(command, cwd=root, env={}, out=out,
                                          name="check-" + re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-"),
                                          timeout=TESTS_TIMEOUT, done_marker="", stdin=asyncio.subprocess.DEVNULL)
        passed = result.code == 0 and not result.timed_out
        said = re.search(r"(\d+) passed", result.output) or re.search(r"Ran (\d+) tests?", result.output)
        return {**step(name, passed, result.seconds,
                       (f"`{check['command']}` passed" + (f" ({said[1]} tests)" if said else "") if passed else
                        "timed out" if result.timed_out else f"`{check['command']}` failed (exit {result.code})"),
                       "" if passed else excerpt(result.output)),
                "signature": None if passed else failing_tests(result)}


    async def packages(self, workspace, out: Path, write_lock: bool) -> dict:
        """The project's npm packages for this copy (node_tools.install: npm ci from its lockfile, install scripts off,
        the network for npm alone), as a step of their own, "Node packages", before its first Node check. In a task's
        copy a lockfile npm had to write is put there, so it is part of the change."""
        package = workspace.root / self.entry["node"]["folder"]
        may_change = getattr(workspace, "may_change", None)
        lock = self.entry["node"]["folder"] + "package-lock.json"
        write_lock = write_lock and may_change is not None and may_change(lock)  # only where its tasks may write
        result = await node_tools.install(self.entry["id"], package, out, write_lock=write_lock)
        return {**result, "step": step("Node packages", result["ok"], 0.0, result["summary"], result["detail"])}

    async def node_step(self, workspace, check: dict, out: Path, packages: dict) -> dict:
        """A desk's npm test, npm run <script> or node <file>.js (node_tools), with Node in node_command's sandbox: the
        copy through an overlay whose writes vanish, its packages read-only, no network, nothing of the home folder.
        Never unsandboxed: where bubblewrap can't run, the step says it did not run and fails."""
        name = check["name"]
        if not packages["ok"]:
            return step(name, False, 0.0, "did not run: the project's packages aren't installed")
        package = workspace.root / self.entry["node"]["folder"]
        try:
            result = await node_tools.run(check["command"], copy=workspace.root, package=package,
                                          modules=packages["modules"], out=out, timeout=TESTS_TIMEOUT,
                                          name="check-" + re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-"))
        except ValueError as error:  # node_tools.NodeRefused too
            return step(name, False, 0.0, f"did not run: {error}")
        passed = result.code == 0 and not result.timed_out
        said = re.search(r"^# pass (\d+)", result.output, re.M) or re.search(r"(\d+) passing", result.output)
        return {**step(name, passed, result.seconds,
                       (f"`{check['command']}` passed" + (f" ({said[1]} tests)" if said else "") if passed else
                        "timed out" if result.timed_out else f"`{check['command']}` failed (exit {result.code})"),
                       "" if passed else excerpt(result.output)),
                "signature": None if passed else failing_tests(result)}


# The Lab's checks (DECISIONS 148, 158), in their order: what ProjectChecks runs without a desk entry.
LAB_CHECKS = (("Python compiles", "compile"), ("No private names", "names"), ("Project tests", "unittest"),
              ("Findings filled", "findings"))
LAB_LABEL = "Python compiles, no private names in committed files, the project's tests (sandboxed), findings filled"


def failing_tests(result) -> list[str] | None:
    """The tests a failed run of a project's tests names, comparable across commits; None when it names none (a
    timeout, a crash before any test ran)."""
    if result.timed_out:
        return None
    found = {" ".join(next(group for group in match.groups() if group).split())
             for match in FAILED_TEST.finditer(result.output)}
    return sorted(found) or None


def step(name: str, passed: bool, seconds: float, summary: str, details: str = "") -> dict:
    return {"name": name, "passed": passed, "seconds": round(seconds, 1), "summary": summary, "excerpt": details}


def excerpt(output: str, limit: int = 30) -> str:
    lines = [line for line in output.splitlines() if line.strip()]
    return "\n".join(lines[-limit:])
