"""Node for project desks and their live previews (node_tools.py, previews.py, DECISIONS 205): npm scripts as checks,
never a shell line; Node's sandbox offline with writes that vanish; npm's install sandbox; a new Python+Node project
whose checks pass in the sandbox; its preview built there and served only at its own address; a change to its packages
or one reaching Node's network or process modules asks once. Never the owner's real projects or registry; no network."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")

from agora_sidecar import node_tools, previews, projects, sandbox_linux, workspace  # noqa: E402
from agora_sidecar.charter import Charter  # noqa: E402


def git(root: Path, *args: str) -> str:
    return subprocess.run(["git", *args], cwd=root, check=True, capture_output=True, text=True).stdout.strip()


def commit(root: Path, message: str) -> str:
    git(root, "add", "-A")
    git(root, "-c", "user.name=Owner", "-c", "user.email=owner@example.invalid", "commit", "-qm", message)
    return git(root, "rev-parse", "HEAD")


def node_problem() -> str:
    if not sys.platform.startswith("linux"):
        return "not Linux"
    try:
        sandbox_linux.node_runtime()
    except ValueError as error:
        return str(error)
    return sandbox_linux.problem()


class CommandTests(unittest.TestCase):
    def test_npm_scripts_are_one_plain_command_never_a_shell_line(self):
        self.assertEqual(node_tools.check_words("npm run build -- --base ./"), ("script", "build", ("--base", "./")))
        self.assertEqual(node_tools.check_words("npm test"), ("script", "test", ()))
        for bad in ("npm install", "npm run build && curl x", "npx vite", "node -e 1", "sh -c x", "npm run lint | tee"):
            with self.assertRaises(node_tools.NodeRefused, msg=bad):
                node_tools.check_words(bad)
        with self.assertRaises(projects.EntryError):  # an npm check needs the entry to say where package.json is
            projects.command_words("npm test", None)
        folder = Path(tempfile.mkdtemp(prefix="pkg-"))
        (folder / "package.json").write_text(json.dumps({"scripts": {
            "build": "NODE_ENV=production vite build", "both": "vite build && node x.js", "env": "echo $HOME",
            "test": "node --test", "native": "esbuild x.js"}}))
        modules = folder / "store" / "node_modules"
        (modules / "vite" / "bin").mkdir(parents=True)
        (modules / "vite" / "bin" / "vite.js").write_text("#!/usr/bin/env node\n")
        (modules / ".bin").mkdir()
        (modules / ".bin" / "vite").symlink_to("../vite/bin/vite.js")
        (modules / "esbuild").mkdir()
        (modules / "esbuild" / "esbuild").write_bytes(b"\x7fELF")
        (modules / ".bin" / "esbuild").symlink_to("../esbuild/esbuild")
        argv, env = node_tools.script_argv(folder, modules, ("script", "build", ()))
        self.assertEqual((argv, env), ([str(folder / "node_modules" / "vite" / "bin" / "vite.js"), "build"],
                                       {"NODE_ENV": "production"}))
        self.assertEqual(node_tools.script_argv(folder, None, ("script", "test", ()))[0], ["--test"])
        for name in ("both", "env", "native", "missing"):
            with self.assertRaises(node_tools.NodeRefused, msg=name):
                node_tools.script_argv(folder, modules, ("script", name, ()))

    def test_npm_installs_with_the_network_but_no_install_scripts_and_nothing_of_the_project(self):
        if node_problem():
            self.skipTest(node_problem())
        places = [Path(tempfile.mkdtemp(prefix=p)) for p in ("stage-", "cache-", "npmrc-")]
        command = sandbox_linux.npm_command(["ci"], staging=places[0], cache=places[1], config=places[2],
                                            home=Path("/home/owner"))
        self.assertIn("--share-net", command)
        self.assertEqual([command[i + 1] for i, w in enumerate(command) if w == "--bind"],
                         [os.path.realpath(places[0]), os.path.realpath(places[1])])
        self.assertIn("npm_config_ignore_scripts", command)
        self.assertIn("--ignore-scripts", command)
        with self.assertRaises(ValueError):
            sandbox_linux.npm_command(["run", "build"], staging=places[0], cache=places[1], config=places[2])


@unittest.skipIf(node_problem(), "needs Node and bubblewrap: Node never runs unsandboxed")
class SandboxTests(unittest.IsolatedAsyncioTestCase):
    async def test_a_node_check_runs_offline_and_what_it_writes_vanishes(self):
        copy = Path(tempfile.mkdtemp(prefix="copy-"))
        (copy / "package.json").write_text(json.dumps({"type": "module", "scripts": {"test": "node --test"}}))
        (copy / "test").mkdir()
        (copy / "test" / "probe.test.js").write_text(
            "import { test } from 'node:test';\nimport assert from 'node:assert/strict';\n"
            "import { writeFileSync } from 'node:fs';\nimport { connect } from 'node:net';\n"
            "test('writes in memory', () => writeFileSync('made.txt', 'x'));\n"
            "test('no network', async () => {\n  const failed = await new Promise((done) => {\n"
            "    const s = connect(443, '1.1.1.1'); s.on('connect', () => done(false)); s.on('error', () => done(true));\n"
            "    setTimeout(() => done(true), 3000); });\n  assert.ok(failed);\n});\n")
        result = await node_tools.run("npm test", copy=copy, package=copy, modules=None, out=copy.parent / "out-1",
                                      name="probe", timeout=60)
        self.assertEqual(result.code, 0, result.output)
        self.assertFalse((copy / "made.txt").exists(), "its writes landed in memory, not in the copy")


@unittest.skipIf(node_problem(), "needs Node and bubblewrap: Node never runs unsandboxed")
class ProjectTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")
        os.environ["AGORA_PROJECTS_ROOT"] = self.root = tempfile.mkdtemp(prefix="projects-")
        self.charter = Charter()

    async def asyncTearDown(self):
        os.environ.pop("AGORA_PROJECTS_ROOT", None)

    async def test_a_python_and_node_project_its_checks_pass_and_its_preview_serves_only_its_own_address(self):
        starts = projects.ProjectStarts(self.charter)
        card = await starts.propose(self.charter.get("genesis"), {
            "name": "Rain Map", "purpose": "Public rainfall and river data by state, on a map.",
            "stack": "a python pipeline and a d3 js site", "done": "a map of every state"})
        payload, entry = card["payload"], card["payload"]["entry"]
        self.assertEqual(payload["stack"], "python+node")
        self.assertTrue(payload["dry_run"]["passed"], payload["dry_run"])
        self.assertEqual([s["name"] for s in payload["dry_run"]["steps"]],
                         ["Python compiles", "Project tests", "Node packages", "JS tests", "Site builds"])
        self.assertEqual((entry["auto_apply"], entry["node"], entry["preview"]),
                         (True, {"folder": ""}, {"static": "dist/", "build": "npm run build"}))
        self.assertIn("package-lock.json", entry["writable"])
        self.assertEqual(self.charter.resolve(card["id"], "approve")["status"], "approved")

        shown = previews.Previews()
        shown.port = 8799
        desk = projects.entry("rain-map")
        field = shown.field(desk)
        self.assertEqual((field["profile"], field["state"]), ("preview-rain-map", "idle"))
        host = f"rain-map-{shown.key}.preview.localhost:8799"
        self.assertEqual(shown.answer(host, "/").status, 503, "building")
        await shown.building["rain-map"]
        page = shown.answer(host, "/")
        self.assertEqual((page.status, page.content_type), (200, "text/html; charset=utf-8"), page.body)
        self.assertIn(b"<h1>Rain Map</h1>", page.body)
        self.assertIn("default-src 'self'", page.headers["Content-Security-Policy"])
        self.assertEqual(shown.answer(host, "/main.js").content_type, "text/javascript; charset=utf-8")
        part = shown.answer(host, "/main.js", "bytes=0-7")  # a map's own PMTiles file is read in ranges
        self.assertEqual((part.status, part.body), (206, b"document"))
        for path in ("/../package.json", "/%2e%2e/package.json", "/.gitignore", "/missing.js"):
            self.assertEqual(shown.answer(host, path).status, 404, path)
        for other in (f"rain-map-{'0' * 16}.preview.localhost:8799", f"rain-map-{shown.key}.preview.localhost:8765",
                      f"data-project-{shown.key}.preview.localhost:8799"):
            self.assertEqual(shown.answer(other, "/").status, 404, other)
        self.assertIsNone(shown.answer("127.0.0.1:8799", "/"), "the server's own requests go on")
        self.assertFalse((Path(self.root) / "rain-map" / "dist").exists(), "built into Hyprtown's records, not the checkout")

    async def test_a_change_to_its_packages_or_reaching_node_s_network_asks_once(self):
        repo = Path(tempfile.mkdtemp(prefix="repo-"))
        git(repo, "init", "-q", "-b", "main")
        (repo / "src").mkdir()
        (repo / "package.json").write_text(json.dumps({"name": "x", "scripts": {"test": "node --test"}}))
        (repo / "src" / "a.js").write_text("export const a = 1;\n")
        base = commit(repo, "base")
        (repo / "src" / "a.js").write_text("import { exec } from 'node:child_process';\nexport const a = 1;\n")
        self.assertEqual(workspace.project_denied_code(repo, base, commit(repo, "exec")),
                         ["src/a.js adds “from 'node:child_process'”"])
        (repo / "package.json").write_text(json.dumps({"name": "x", "scripts": {"test": "node --test"},
                                                       "dependencies": {"d3": "^7.9.0"}}))
        (repo / "src" / "a.js").write_text("export const a = 2;\n")
        head = commit(repo, "d3")
        self.assertEqual(workspace.project_denied_code(repo, git(repo, "rev-parse", "HEAD~1"), head),
                         ["package.json changes its dependencies"])


if __name__ == "__main__":
    unittest.main()
