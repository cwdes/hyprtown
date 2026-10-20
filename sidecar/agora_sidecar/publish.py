"""Publishing Builder's merged work to GitHub, and merging GitHub's newer work in (DECISIONS 52, 54, 272).

Builder's merges land only in the user's local branch. Once its merges settle, the Agora server either publishes that
branch to GitHub on its own (DECISIONS 272) or asks the user, as an approval filed in Builder's name (`github.publish`),
to publish it or, when GitHub has commits the branch lacks, to merge them in first. Settled (DECISIONS 259; on 16 Oct
six "Publish main" cards came in 17 hours, one per merge, five pressed within three minutes): no job of the Mason's
running or queued, no run of its working or merging, and no new merge, for SETTLE_SECONDS (5 minutes), and never later
than SETTLE_MOST (2 hours) after the first merge not yet published.

On its own (DECISIONS 272: cards that aren't needed, and approvals that take the owner out of the game, should go; 9
of 24 confirmations outside the game in one week were a publish, each pressed within seconds): only while all of these
hold, read afresh each time (publishes_on_its_own()): AGORA_PUBLISH_ON_ITS_OWN isn't "0"; the requester holds
github.publish at a level that asks (Do with my OK, or Do and tell me, which for this capability still asks); and GitHub
says the repository is private (github_visibility(): `gh repo view <owner>/<repo> --json visibility,isPrivate` with the
owner's own sign-in; gh missing, not signed in, unreachable or any other answer counts as "can't tell", which is never
private). Then, once merges settle:
- the branch only ahead of GitHub: exactly the head commit just read is pushed, after the same checks a press runs
  (_check_publish), with no card; the owner is told afterwards as a tell notice in the world (presence.find_owner, the
  phone while they're away), "Published N commits to GitHub", or why it couldn't, and the morning brief counts them;
- GitHub with commits the branch lacks (the owner merged pull requests there and hasn't pulled): nothing is filed or
  pushed; the settle waits on (`behind` in its record), looked at locally every POLL_SECONDS, until the branch holds
  GitHub's tip as this checkout last fetched it (the owner's `git pull --no-rebase --no-edit`), then publishes.
Otherwise (a public repository, one whose visibility can't be read, the setting off), the card as before (DECISIONS 52):
the one request pins the branch's head commit and lists the commits it publishes; a newer merge makes a new request (a
new card id) that replaces it (`replaces` in its payload, so the world and the phone don't ring for it again), and a
press on the old one does nothing (the exact-commit check below). Those pushes and merges wait for the user's OK, from
the world or the phone; the charter never makes one automatic (Charter.file never resolves). In About the user can also
check GitHub and publish or merge by their own click, on exactly the commits the card shows (confirmed outside the game,
outside.py).

What is enforced here, in code:
- Fast-forward only, never forced: the one push is `push --porcelain <remote> <sha>:refs/heads/<branch>`, with no
  `+`, `--force`, `--mirror`, `--delete`, `--tags` or `--all`, so GitHub takes it only if it adds to what it has.
  Syncing is `merge` (fast-forward when it can, else a merge commit), never `rebase` and never `pull`.
- Exact commits: a request carries the local tip and GitHub's tip it was filed on; deciding re-reads both and does
  nothing if either moved (a push on its own: the tips of the read just made). A request that no longer fits is
  withdrawn (Charter.withdraw), and at most one waits. While
  one waits, the same two tips are read locally (rev-parse, never the network) every POLL_SECONDS: once either moved,
  a press could only be refused, so it is withdrawn then, saying why, instead of failing hours later on the press
  (apr_d79bddd4 waited 4 hours on 16 Oct, then "main moved on"), and a fresh request follows once the Mason's work
  settles, if there is still something to publish.
- Where it goes: the branch's upstream remote must be GitHub for both fetching and pushing (every URL of `remote
  get-url --all` and `remote get-url --push --all`, which resolve `pushurl` and `insteadOf`; git pushes to each push
  URL a remote holds), the same owner and repository. URLs are shown
  rebuilt as https://github.com/<owner>/<repo>, never with user info. Its visibility is asked of that same owner and
  repository.
- The user's own git login, in this process only: git runs here with the user's credential helper and no prompts
  (GIT_TERMINAL_PROMPT=0, BatchMode ssh); sandboxed runs never see it (sandbox.py replaces their environment). gh, the
  same, with prompts off (GH_PROMPT_DISABLED). Fetch, push and gh run in their own process group, killed whole when
  they run out of time; local merges have no timeout (killing one would leave the checkout mid-merge).
- Nothing reaches GitHub by itself: no git runs when the Publisher is made or in snapshot(). Git runs when the
  world asks (Check GitHub, Publish), once merges settle, when a request is decided, and (local reads only) while a
  request or a settle waits.
- With --fake, GitHub is made up (FakeRemote, in memory, its visibility "" unless a test sets it) and nothing is
  fetched or pushed; everything says so.
- Merging GitHub's work in (a request, or the user's own click in About on the exact commits shown) needs the branch
  checked out, a clean tracked copy, no merge (or cherry-pick, revert, rebase, git am) under way and no merged world baking. A
  request or card that would bring in changes to data/charter.json or sidecar/ (the authority and the code that
  enforces it) says so plainly before anyone decides (authority()). A merge that leaves the branch ahead of GitHub is
  followed by a request to publish it (on its own: the next settle publishes it).

Records: AGORA_HOME/publish.json, {"history": [the last 50 pushes and merges], "handled": [merged run ids],
"settling": the merges waiting to settle ({run_id, seed, agent, first_at, merge_at, tries?, retry_at?, behind?}) or
null, "replaces": the id of a request withdrawn as stale whose successor replaces it, or ""}: a restart keeps a settle
under way. A settle ends only once a request is filed (or exactly it already waits), the branch is published on its own,
or there is nothing to ask; when GitHub can't be read then, it waits on, looked at again from RETRY_FIRST backing off
to RETRY_MOST."""
from __future__ import annotations

import asyncio
import json
import logging
import os
import re
import shutil
import signal
import subprocess
import time
from pathlib import Path
from typing import Awaitable, Callable

from . import workspace as ws_module
from .charter import PUBLISH, Charter, ProposalError, RetryLater, now
from .store import agora_home, write_json

log = logging.getLogger("agora")

NET_TIMEOUT = 60.0      # fetch, push: the whole process group is killed when it runs out
LOCAL_TIMEOUT = 20.0    # read-only local commands (rev-parse, rev-list, log, status, config, remote get-url)
                        # merge and merge --abort: no timeout (local, and killing one leaves the checkout mid-merge)
GITHUB_URL = re.compile(r"^(?:https://(?:[^@/]+@)?github\.com/|git@github\.com:|ssh://git@github\.com/)"
                        r"(?P<owner>[A-Za-z0-9-]{1,39})/(?P<repo>[A-Za-z0-9._-]{1,100}?)(?:\.git)?/?$")
# An owner and a repository as gh is asked about them: never one gh could read as an option (a leading "-").
GITHUB_NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9-]{0,38}")
GITHUB_REPO = re.compile(r"[A-Za-z0-9._][A-Za-z0-9._-]{0,99}")
PUBLISH_KIND = "repo.publish"
SYNC_KIND = "repo.sync"
KINDS = (PUBLISH_KIND, SYNC_KIND)
RECORDS = "publish.json"
KEEP_HISTORY = 50
KEEP_HANDLED = 100
SHOWN_COMMITS = 5
# GitHub's changes to these paths are named on a repo.sync request: the charter, the seed, the personas and the
# Agora server's own code (what workspace.WRITABLE keeps Builder away from).
# What a Builder merge can never touch (workspace.WRITABLE) and GitHub's commits can: the charter, the seed and the
# personas, and the Agora server that enforces them. A merge of GitHub's work that touches them says so, and is decided
# in the world, never from the phone (relay.Relay.decidable).
PROTECTED = ("data/", "sidecar/")
OFFLINE = "(offline test: nothing leaves this Mac)"
STALE = "GitHub or main moved since you looked; check again."
# What a push or a merge the server was doing when it stopped says afterwards: [push, merge].
INTERRUPTED = ("The Hyprtown server stopped during this; whether it reached GitHub shows at the next check.",
               "The Hyprtown server stopped during this merge; git status in a terminal says whether your branch was "
               "left mid-merge (git merge --abort undoes it).")
MOOT = "main and GitHub changed since; this no longer applies."
REPLACED = "Replaced by a newer request."
# A waiting request whose tips moved (check_stale): a press could only be refused.
MOVED = ("{branch} moved on since this was asked, so pressing it would do nothing; a fresh request follows if there's "
         "still something to publish.")
GITHUB_MOVED = ("GitHub moved since this was asked, so pressing it would do nothing; a fresh request follows if there's "
                "still something to publish.")
SETTLE_SECONDS = 300.0  # the Mason's work has settled: no job of its running or queued, and no merge, this long
SETTLE_MOST = 7200.0  # never later than this after the first merge not yet published
POLL_SECONDS = 30.0  # the settle and the stale check (local reads only)
RETRY_FIRST, RETRY_MOST = 60.0, 1800.0  # GitHub couldn't be read when merges settled: look again, backing off to this
MASON_LIVE = ("proposed", "running", "waiting", "paused")  # jobs.LIVE: running, or queued on its card
# Publishing on its own (DECISIONS 272): "0" in the server's environment turns it off, and every publish asks again.
ON_ITS_OWN = "AGORA_PUBLISH_ON_ITS_OWN"
OWN_BY = "Hyprtown"  # who a push made on its own is recorded as having made
GH_TIMEOUT = 20.0  # gh asking GitHub whether the repository is private: its process group is killed after this
VISIBILITIES = ("private", "public", "internal")
# A push on its own that GitHub turned down for having newer commits: nothing to ask, the owner's pull brings them in.
OWN_BEHIND = ("GitHub has newer commits; nothing was pushed. Once you pull them in (git pull --no-rebase --no-edit), "
              "the Mason's merges publish on their own.")
_NAME = re.compile(r"[A-Za-z0-9._-]{1,64}")
_BRANCH = re.compile(r"[A-Za-z0-9._/-]{1,100}")
_SHA = re.compile(r"[0-9a-f]{40}")
_USERINFO = re.compile(r"(?i)\b([a-z][a-z0-9+.-]*://)[^/@\s]+@")
# What a push GitHub turned down for not adding to what it has looks like (git's porcelain and messages).
_BEHIND = re.compile(r"\[rejected\]|non-fast-forward|fetch first|\(stale info\)")
# The files the running server was loaded from (lifecycle.watched): a merge changing one makes it ask to restart.
_RESTARTS = re.compile(r"sidecar/agora_sidecar/.+\.py|sidecar/pyproject\.toml|sidecar/uv\.lock|data/charter\.json"
                       r"|data/world_seed\.json|data/personas/[^/]+\.md")
CHARTER_FILE = "data/charter.json"
SERVER_FOLDER = "sidecar/"
SHOWN_PATHS = 8

Runner = Callable[..., subprocess.CompletedProcess]


class PublishError(Exception):
    """Refused at decision time: the request no longer fits (the approval fails, a click is refused)."""


class PublishBlocked(PublishError):
    """Something the user can fix (another push running, uncommitted changes): try again."""


def env() -> dict:
    """git's environment: never a prompt, never an optional lock in the user's checkout."""
    return {**ws_module._env(), "GIT_TERMINAL_PROMPT": "0", "GIT_ASKPASS": "", "SSH_ASKPASS": "",
            "GCM_INTERACTIVE": "never", "GIT_OPTIONAL_LOCKS": "0",
            "GIT_SSH_COMMAND": "ssh -o BatchMode=yes -o ConnectTimeout=15"}


def scrub(text: object, limit: int = 300) -> str:
    """Output fit to show anyone: no user info in URLs (tokens live there), one line, bounded."""
    words = " ".join(_USERINFO.sub(r"\1", str(text or "")).split())
    return words if len(words) <= limit else words[: limit - 1].rstrip() + "…"


def run_command(command: list[str], cwd: Path, timeout: float | None, *, network: bool = False,
                environment: dict | None = None) -> subprocess.CompletedProcess:
    """One command, no stdin. A network one runs in its own process group, and the whole group (git, its https or
    ssh helper, the credential helper) is killed if it runs out of time. `environment`: git's (env()) unless given."""
    environment = env() if environment is None else environment
    if not network:
        return subprocess.run(command, cwd=cwd, env=environment, stdin=subprocess.DEVNULL, capture_output=True,
                              text=True, timeout=timeout)
    process = subprocess.Popen(command, cwd=cwd, env=environment, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                               stderr=subprocess.PIPE, text=True, start_new_session=True)
    try:
        out, err = process.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except (ProcessLookupError, PermissionError):
            pass
        out, err = process.communicate()
        raise subprocess.TimeoutExpired(command, timeout or 0, out, err) from None
    return subprocess.CompletedProcess(command, process.returncode, out, err)


def run_git(argv: list[str], cwd: Path, timeout: float | None, *, network: bool = False) -> subprocess.CompletedProcess:
    """git with hooks and fsmonitor off (workspace.GIT), as the rest of the server runs it."""
    return run_command([*ws_module.GIT, *argv], cwd, timeout, network=network)


def plural(count: int, word: str) -> str:
    return f"{count} {word}{'' if count == 1 else 's'}"


def on_its_own_enabled() -> bool:
    """Whether the Mason's settled merges may publish on their own at all (DECISIONS 272): on unless the server's
    environment says AGORA_PUBLISH_ON_ITS_OWN=0."""
    return os.environ.get(ON_ITS_OWN, "1").strip() != "0"


def gh_env() -> dict:
    """gh's environment: the server's own (the owner's sign-in, kept in their keyring or gh's config), never a prompt,
    only github.com."""
    return {**env(), "GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1", "GH_NO_EXTENSION_UPDATE_NOTIFIER": "1",
            "GH_SPINNER_DISABLED": "1", "NO_COLOR": "1", "GH_HOST": "github.com", "GH_PAGER": "cat", "PAGER": "cat"}


def github_visibility(name: str, cwd: Path, *, runner: Callable[..., subprocess.CompletedProcess] | None = None,
                      which: Callable[[str], str | None] = shutil.which) -> tuple[str, str]:
    """Whether GitHub says `name` (owner/repo, as GITHUB_URL read it) is private, asked of gh with the owner's own
    sign-in: ("private" | "public" | "internal", "") or ("", why it can't tell). Private needs both of gh's answers to
    agree (visibility PRIVATE and isPrivate true). gh missing, not signed in, GitHub unreachable or slower than
    GH_TIMEOUT, or any answer it doesn't know is "" (DECISIONS 272: then nothing publishes on its own)."""
    owner, _, repo = name.partition("/")
    if not (GITHUB_NAME.fullmatch(owner or "") and GITHUB_REPO.fullmatch(repo or "")) or repo in (".", ".."):
        return "", "not a GitHub repository name"
    gh = which("gh")
    if not gh:
        return "", "gh isn't installed where the Hyprtown server can find it"
    argv = [gh, "repo", "view", f"{owner}/{repo}", "--json", "visibility,isPrivate"]
    try:
        result = (runner or run_command)(argv, cwd, GH_TIMEOUT, network=True, environment=gh_env())
    except subprocess.TimeoutExpired:
        return "", f"GitHub didn't answer gh within {GH_TIMEOUT:g} seconds"
    except OSError as error:
        return "", f"gh couldn't run: {scrub(error, 120)}"
    if result.returncode != 0:
        said = scrub(result.stderr or result.stdout or "gh failed", 160)
        if "gh auth login" in said or "GH_TOKEN" in said:
            return "", "gh isn't signed in"
        return "", f"gh couldn't tell: {said}"
    try:
        answer = json.loads(result.stdout or "")
    except ValueError:
        return "", "gh's answer wasn't readable"
    if not isinstance(answer, dict):
        return "", "gh's answer wasn't readable"
    visibility, private = str(answer.get("visibility") or "").lower(), answer.get("isPrivate")
    if visibility == "private" and private is True:
        return "private", ""
    if visibility in ("public", "internal") and private is False:
        return visibility, ""
    return "", "gh's answer didn't say plainly whether it is private"


def authority(paths: list[str], *, done: bool = False) -> dict:
    """What merging GitHub's work would change of the Agora's authority (data/charter.json: who may do what) and of
    the Agora server (sidecar/: the code that enforces it), said plainly: {"touches": [paths, at most SHOWN_PATHS],
    "warning": "" | "This brings in changes to the charter and the Agora server; the server will ask to restart."}.
    The restart clause only when a file the running server was loaded from changes (lifecycle.watched)."""
    touched = [p for p in paths if p.startswith(PROTECTED)]
    data = [p for p in touched if not p.startswith(SERVER_FOLDER)]
    parts = [name for name, hit in (("the charter" if CHARTER_FILE in data else "Hyprtown's data", bool(data)),
                                    ("the Hyprtown server", len(data) < len(touched))) if hit]
    if not parts:
        return {"touches": [], "warning": ""}
    restart = any(_RESTARTS.fullmatch(p) for p in touched)
    words = f"This {'brought' if done else 'brings'} in changes to {' and '.join(parts)}"
    words += (f"; the server {'asks' if done else 'will ask'} to restart." if restart else ".")
    return {"touches": touched[:SHOWN_PATHS], "warning": words}


class FakeRemote:
    """A made-up GitHub for --fake: one branch tip in memory. It never fetches or pushes anything. Its tip is
    taken lazily (no git at start): what main held before the first merge it hears of, else main itself. Its
    visibility is "" (can't tell, so every publish asks) unless a test makes it private."""

    def __init__(self) -> None:
        self.tip = ""
        self.visibility = ""


class Publisher:
    def __init__(self, charter: Charter, runs, fake: bool, publish: Callable[[dict], Awaitable[None]],
                 on_approvals: Callable[[], Awaitable[None]] | None, *, repo: Path | None = None, relay=None,
                 allow_local: bool = False, runner: Runner | None = None, settle_seconds: float = SETTLE_SECONDS,
                 clock: Callable[[], float] = time.time,
                 visibility: Callable[[str], tuple[str, str]] | None = None, on_its_own: bool | None = None):
        self.charter = charter
        self.runs = runs
        self.fake = fake
        self.publish = publish
        self.on_approvals = on_approvals
        self.repo = Path(repo) if repo else ws_module.repo_root()
        self.relay = relay
        self.allow_local = allow_local
        self.runner: Runner = runner or run_git
        self.remote = FakeRemote() if fake else None
        self.busy = ""  # "" | "fetching" | "pushing" | "syncing"
        self.jobs: set[asyncio.Task] = set()
        self.lock = asyncio.Lock()
        self.considering = False  # a settle being asked about now (the watcher's and a merge's ticks never both ask)
        self.agent_jobs = None  # jobs.Jobs, set by the server: whether the Mason has work running or queued
        self.settle_seconds = settle_seconds
        self.clock = clock
        self.watcher: asyncio.Task | None = None
        # Publishing on its own (DECISIONS 272): whether it may at all, how GitHub is asked whether the repository is
        # private (github_visibility, or a test's stand-in), and who is told afterwards (presence.OwnerPresence, set
        # by the server; without it, the relay's phone line while the owner is away).
        self.own = on_its_own_enabled() if on_its_own is None else on_its_own
        self.visibility = visibility
        self.presence = None
        self.state: dict = {"state": "unknown", "detail": "Not checked yet.", "branch": "", "remote": "", "url": "",
                            "repo_name": "", "remote_branch": "", "sha": "", "remote_sha": "", "ahead": 0,
                            "behind": 0, "commits": [], "incoming": [], "files": 0, "touches": [],
                            "warning": "", "fetched_at": None, "fetch_error": "", "visibility": "",
                            "visibility_detail": ""}
        saved = self._load()
        self.history: list[dict] = saved["history"]
        self.handled: list[str] = saved["handled"]
        self.settling: dict | None = saved["settling"]
        self.replaces: str = saved["replaces"]
        charter.register(PUBLISH_KIND, self.approve_publish)
        charter.register(SYNC_KIND, self.approve_sync)
        self.recover()

    # ---- records -------------------------------------------------------------------------------------------------

    @staticmethod
    def path() -> Path:
        return agora_home() / RECORDS

    def _load(self) -> dict:
        import json

        try:
            data = json.loads(self.path().read_text(encoding="utf-8"))
        except (OSError, ValueError):
            data = {}
        data = data if isinstance(data, dict) else {}
        history, handled, settling = data.get("history"), data.get("handled"), data.get("settling")
        return {"history": [h for h in history if isinstance(h, dict)] if isinstance(history, list) else [],
                "handled": [h for h in handled if isinstance(h, str)] if isinstance(handled, list) else [],
                "settling": settling if isinstance(settling, dict) else None,
                "replaces": data["replaces"] if isinstance(data.get("replaces"), str) else ""}

    def _save(self) -> None:
        try:
            write_json(self.path(), {"history": self.history[-KEEP_HISTORY:], "handled": self.handled[-KEEP_HANDLED:],
                                     "settling": self.settling, "replaces": self.replaces})
        except OSError:
            log.exception("publish.json couldn't be written")

    def recover(self) -> None:
        """At start, from the records alone (no git): a push or merge the server was doing when it stopped says it
        was interrupted. Whether a push reached GitHub shows at the next check; a merge is local, so git status says
        where it stopped."""
        for approval in self.charter.approvals():
            outcome = approval.get("outcome") or {}
            if approval.get("kind") in KINDS and outcome.get("state") == "running":
                self.charter.record_outcome(approval["id"], {
                    **outcome, "state": "interrupted", "finished_at": now(),
                    "summary": INTERRUPTED[approval["kind"] == SYNC_KIND]})
        if self.history and self.history[-1].get("state") == "running":
            self.history[-1] = {**self.history[-1], "state": "interrupted",
                                "detail": INTERRUPTED[self.history[-1].get("action") == "sync"]}
            self._save()

    # ---- what the world sees -------------------------------------------------------------------------------------

    def snapshot(self) -> dict:
        """Cached state only: never runs git (nor gh). `on_its_own`: whether the Mason's settled merges publish without
        a card, as of the last check of GitHub, with `own_detail` saying why not; `published`: the pushes made on
        their own (when, how many commits), for the morning brief."""
        own, why = self.publishes_on_its_own(self.requester(), self.state) if self.state.get("state") == "ready" \
            else (False, "")
        published = [{"at": h.get("finished_at") or h.get("at"), "commits": int(h.get("commits") or 0)}
                     for h in self.history if h.get("by") == OWN_BY and h.get("state") == "done"]
        return {"type": "repo", **self.state, "busy": self.busy, "last": self.history[-1] if self.history else None,
                "sample": self.fake, "on_its_own": own, "own_detail": why, "published": published[-10:]}

    def publishes_on_its_own(self, requester, state: dict) -> tuple[bool, str]:
        """Whether settled merges publish without a card (DECISIONS 272), from records only: the setting on, the
        requester holding github.publish at a level that asks, and the repository private by the last check of GitHub
        (`state`, read just now when deciding). Returns (yes, why not in the owner's words, or "")."""
        if not self.own:
            return False, f"Each publish asks you: publishing on its own is off ({ON_ITS_OWN}=0)."
        if requester is None or self.charter.decide(requester, PUBLISH).outcome != "ask":
            return False, ""
        visibility, detail = str(state.get("visibility") or ""), str(state.get("visibility_detail") or "")
        if visibility == "private":
            return True, ""
        if visibility == "public":
            return False, "Each publish asks you: your GitHub repository is public."
        if visibility == "internal":
            return False, "Each publish asks you: your GitHub repository is visible to its organisation, not private."
        if not detail:
            return False, ""  # never checked yet: nothing to say
        return False, f"Each publish asks you: couldn't tell whether your GitHub repository is private ({detail})."

    def _spawn(self, coroutine) -> asyncio.Task:
        task = asyncio.get_running_loop().create_task(coroutine)
        self.jobs.add(task)
        task.add_done_callback(self._done)
        return task

    def _done(self, task: asyncio.Task) -> None:
        self.jobs.discard(task)
        if not task.cancelled() and task.exception() is not None:
            log.error("publishing: a job failed", exc_info=task.exception())

    async def stop(self) -> None:
        """Cancels and waits for the jobs under way (tests' teardown)."""
        if self.watcher is not None:
            self.watcher.cancel()
            await asyncio.gather(self.watcher, return_exceptions=True)
            self.watcher = None
        jobs = list(self.jobs)
        for task in jobs:
            task.cancel()
        await asyncio.gather(*jobs, return_exceptions=True)

    # ---- git -----------------------------------------------------------------------------------------------------

    def _git(self, *argv: str, check: bool = True) -> str:
        """A read-only local command; its output stripped. Raises PublishError when check and git fails."""
        result = self.runner(list(argv), self.repo, LOCAL_TIMEOUT)
        if check and result.returncode != 0:
            raise PublishError(scrub(result.stderr or result.stdout or f"git {argv[0]} failed"))
        return (result.stdout or "").strip() if result.returncode == 0 else ""

    def _ok(self, *argv: str) -> bool:
        return self.runner(list(argv), self.repo, LOCAL_TIMEOUT).returncode == 0

    def _locate(self) -> dict:
        """The checked-out branch and where it publishes to, from local config only. Returns a state record whose
        "state" is "ready", "detached", "no_upstream" or "not_github"."""
        found = {"state": "ready", "detail": "", "branch": "", "remote": "", "url": "", "repo_name": "",
                 "remote_branch": ""}
        branch = self._git("symbolic-ref", "--quiet", "--short", "HEAD", check=False)
        if not branch:
            return {**found, "state": "detached", "detail": "Your repository isn't on a branch (detached HEAD), so "
                                                            "there is nothing to publish."}
        found["branch"] = branch
        if not _BRANCH.fullmatch(branch) or ".." in branch or branch.startswith("-"):
            return {**found, "state": "no_upstream", "detail": "This branch's name isn't one publishing handles."}
        if self.fake:
            return {**found, "remote": "origin", "remote_branch": branch, "repo_name": "a made-up GitHub",
                    "detail": "Offline test: a made-up GitHub; nothing leaves this Mac."}
        remote = self._git("config", "--get", f"branch.{branch}.remote", check=False)
        merge = self._git("config", "--get", f"branch.{branch}.merge", check=False)
        if not remote or not merge:
            return {**found, "state": "no_upstream",
                    "detail": f"{branch} has no upstream branch on GitHub (git push -u origin {branch} sets one)."}
        upstream = merge.removeprefix("refs/heads/")
        if (not _NAME.fullmatch(remote) or remote in (".", "..") or remote.startswith("-")
                or not merge.startswith("refs/heads/")
                or not _BRANCH.fullmatch(upstream) or ".." in upstream or upstream.startswith("-")):
            return {**found, "state": "no_upstream",
                    "detail": f"{branch}'s upstream isn't a branch of a named remote, so publishing can't use it."}
        found.update(remote=remote, remote_branch=upstream)
        # Every URL, not the first: a remote may hold several, and git pushes to each of them.
        fetch_urls = self._git("remote", "get-url", "--all", remote, check=False).splitlines()
        push_urls = self._git("remote", "get-url", "--push", "--all", remote, check=False).splitlines()
        places = {self._where(url) for url in fetch_urls + push_urls}
        place = next(iter(places)) if len(places) == 1 else None
        if not fetch_urls or not push_urls or place is None:
            return {**found, "state": "not_github",
                    "detail": f"{branch}'s upstream ({remote}) doesn't fetch from and push to the same GitHub "
                              "repository, so publishing stays off."}
        found.update(url=place[0], repo_name=place[1])
        return found

    def _where(self, url: str) -> tuple[str, str] | None:
        """(display URL, owner/repo) for a GitHub URL; None for anything else. Tests may allow a local bare repo."""
        match = GITHUB_URL.fullmatch(url.strip())
        if match:
            owner, name = match["owner"], match["repo"]
            return f"https://github.com/{owner}/{name}".lower(), f"{owner}/{name}"
        if self.allow_local and url.startswith("/") and Path(url).is_dir():
            return "", Path(url).resolve().as_posix()
        return None

    def _read(self, fetch: bool, seed: str = "") -> dict:
        """Where main and GitHub stand (a thread: it may fetch)."""
        found = self._locate()
        state = {**self.state, **found, "sha": "", "remote_sha": "", "ahead": 0, "behind": 0, "commits": [],
                 "incoming": [], "files": 0, "touches": [], "warning": ""}
        if found["state"] != "ready":
            return state
        branch, remote, upstream = found["branch"], found["remote"], found["remote_branch"]
        tracking = f"refs/remotes/{remote}/{upstream}"
        local = self._git("rev-parse", "--verify", "--quiet", f"refs/heads/{branch}^{{commit}}")
        if self.fake:
            if not self.remote.tip:
                self.remote.tip = seed if seed and self._ok("merge-base", "--is-ancestor", seed, local) else local
            remote_sha = self.remote.tip
            state.update(fetched_at=now(), fetch_error="", visibility=self.remote.visibility,
                         visibility_detail="" if self.remote.visibility else "a made-up GitHub")
        else:
            if fetch:
                try:
                    result = self.runner(["fetch", "--no-tags", remote, f"+refs/heads/{upstream}:{tracking}"],
                                         self.repo, NET_TIMEOUT, network=True)
                except subprocess.TimeoutExpired:  # said as such; what this checkout last saw still shows
                    result = subprocess.CompletedProcess([], 1, "", f"GitHub didn't answer within {NET_TIMEOUT:g} "
                                                                    "seconds, so git was stopped.")
                if result.returncode == 0:
                    state.update(fetched_at=now(), fetch_error="")
                    # Asked afresh with every fetch: what publishing on its own rests on (DECISIONS 272).
                    state["visibility"], state["visibility_detail"] = self._visibility(found)
                else:
                    state["fetch_error"] = "Couldn't reach GitHub: " + scrub(result.stderr or result.stdout or
                                                                              "git fetch failed")
                    state["visibility"], state["visibility_detail"] = "", "GitHub couldn't be reached"
            remote_sha = self._git("rev-parse", "--verify", "--quiet", f"{tracking}^{{commit}}", check=False)
        state.update(sha=local, remote_sha=remote_sha)
        if remote_sha:
            state["ahead"] = int(self._git("rev-list", "--count", f"{remote_sha}..{local}") or 0)
            state["behind"] = int(self._git("rev-list", "--count", f"{local}..{remote_sha}") or 0)
            span, back = f"{remote_sha}..{local}", f"{local}..{remote_sha}"
        else:  # GitHub doesn't have the branch yet: publishing creates it
            state["ahead"] = int(self._git("rev-list", "--count", local) or 0)
            span, back = local, ""
        state["commits"] = self._commits(span) if state["ahead"] else []
        if state["behind"]:
            state["incoming"] = self._commits(back)
            paths = self._incoming_paths(local, remote_sha)
            state["files"] = len(paths)
            state.update(authority(paths))
        where = state["repo_name"] or "GitHub"
        if state["ahead"] and state["behind"]:
            state["detail"] = (f"{branch} and GitHub have both moved on: {plural(state['behind'], 'commit')} on GitHub "
                               f"aren't in {branch}, and {plural(state['ahead'], 'commit')} of yours aren't on GitHub.")
        elif state["behind"]:
            state["detail"] = f"GitHub has {plural(state['behind'], 'commit')} your {branch} doesn't."
        elif state["ahead"]:
            state["detail"] = f"{branch} is {plural(state['ahead'], 'commit')} ahead of GitHub ({where})."
        else:
            state["detail"] = f"{branch} and GitHub ({where}) hold the same commits."
        return state  # with --fake, "sample" says the GitHub is made up

    def _visibility(self, found: dict) -> tuple[str, str]:
        """Whether GitHub says the located repository is private (a thread: gh may reach GitHub). A test's stand-in
        when given; a remote that isn't GitHub (the tests' local bare repositories) can't be private."""
        if self.visibility is not None:
            visibility, detail = self.visibility(found["repo_name"])
        elif not found.get("url"):
            return "", "not a GitHub repository"
        else:
            visibility, detail = github_visibility(found["repo_name"], self.repo)
        if visibility not in VISIBILITIES:
            return "", scrub(detail or "it couldn't be read", 160)
        return visibility, ""

    def _incoming_paths(self, local: str, remote_sha: str) -> list[str]:
        """The files GitHub's side changed since the two met: what a merge would bring in. NUL-separated (-z), so a
        name with spaces, quotes or non-ASCII letters is read as it is, never as git's quoted form."""
        names = self._git("diff", "--name-only", "--no-renames", "-z", f"{local}...{remote_sha}")
        return [name for name in names.split("\0") if name]

    def _commits(self, span: str) -> list[dict]:
        lines = self._git("log", "--format=%H%x09%s", "-n", str(SHOWN_COMMITS), span, check=False)
        commits = []
        for line in lines.splitlines():
            sha, _, subject = line.partition("\t")
            if _SHA.fullmatch(sha):
                commits.append({"sha": sha[:8], "subject": scrub(subject, 80)})
        return commits

    async def refresh(self, fetch: bool, seed: str = "") -> dict:
        """Reads where main and GitHub stand (fetching first when asked), then tells every world."""
        async with self.lock:
            fetching = fetch and not self.fake and not self.busy
            if fetching:
                self.busy = "fetching"
                await self.publish(self.snapshot())
            try:
                self.state = await asyncio.to_thread(self._read, fetch and not self.fake, seed)
            except Exception as error:  # say so; never a stale "ready"
                log.exception("publishing: reading the repository failed")
                self.state = {**self.state, "state": "unknown", "detail": f"Couldn't read the repository: {scrub(error)}"}
            finally:
                if fetching and self.busy == "fetching":  # a decision may have started a push meanwhile
                    self.busy = ""
        await self.publish(self.snapshot())
        return self.state

    # ---- after a merge -------------------------------------------------------------------------------------------

    def observe(self, snapshot: dict, event: dict) -> None:
        """Runs.watch: a task's merge, once its world has been built, is worth asking about GitHub."""
        if event.get("type") != "run.merge" or snapshot.get("source") != "task":
            return
        merge = event.get("merge") if isinstance(event.get("merge"), dict) else {}
        if merge.get("status") != "merged" or merge.get("baking") is not False:
            return
        run_id = str(snapshot.get("id", ""))
        if not run_id or run_id in self.handled:
            return
        self.handled.append(run_id)
        del self.handled[:-KEEP_HANDLED]
        self._save()
        seed = str((snapshot.get("review") or {}).get("base", "")) if isinstance(snapshot.get("review"), dict) else ""
        self.queue(run_id, seed, str(snapshot.get("contractor_id") or "builder"))
        self._spawn(self.tick())  # settled already only when settle_seconds is 0 (tests); else the watcher files it

    # ---- settling ------------------------------------------------------------------------------------------------

    def queue(self, run_id: str, seed: str, agent: str, merged: bool = True) -> None:
        """A merge (or a request withdrawn as stale) waits for the Mason's work to settle before anything is filed:
        the newest run asks, the earliest seed stands (FakeRemote's lazy tip), the first merge's time caps the wait."""
        now = self.clock()
        before = self.settling or {}
        self.settling = {"run_id": run_id or str(before.get("run_id") or ""),
                         "seed": str(before.get("seed") or seed or ""), "agent": agent or "builder",
                         "first_at": float(before.get("first_at") or now),
                         "merge_at": now if merged else float(before.get("merge_at") or 0.0),
                         "busy_at": float(before.get("busy_at") or 0.0)}
        self._save()
        self.start()

    def mason_busy(self, agent: str) -> bool:
        """The agent's work isn't settled: a job of its running or queued, a run of its working, or a merge of its
        being made or baked into the world."""
        jobs = getattr(self.agent_jobs, "items", None) or []
        if any(j.get("agent_id") == agent and j.get("state") in MASON_LIVE and not j.get("sample") for j in jobs):
            return True
        for run in (self.runs.snapshots.values() if self.runs is not None else []):
            if run.get("contractor_id") != agent or run.get("source") != "task":
                continue
            merge = run.get("merge") if isinstance(run.get("merge"), dict) else {}
            if run.get("status") == "running" or merge.get("baking") or merge.get("status") == "merging":
                return True
        return False

    def settled(self) -> bool:
        """Whether the merges waiting have settled (no Mason work and no merge for settle_seconds), or waited long
        enough (SETTLE_MOST since the first). Never while a push or a merge of GitHub's work is under way."""
        waiting = self.settling
        if not waiting or self.busy in ("pushing", "syncing"):
            return False
        if waiting.get("behind"):
            return False  # GitHub has commits the branch lacks: it waits for the owner's pull (tick, _caught_up)
        now = self.clock()
        if now < float(waiting.get("retry_at") or 0.0):
            return False  # GitHub couldn't be read last time: backing off
        if self.mason_busy(str(waiting.get("agent") or "builder")):
            waiting["busy_at"] = now  # kept in memory: after a restart, the next look sees the work again
        quiet_since = max(float(waiting.get("merge_at") or 0.0), float(waiting.get("busy_at") or 0.0))
        return now - quiet_since >= self.settle_seconds or now - float(waiting.get("first_at") or now) >= SETTLE_MOST

    def start(self) -> None:
        """The watcher: every POLL_SECONDS, the settle and the stale check (the server starts it; a merge too)."""
        if self.watcher is not None and not self.watcher.done():
            return
        try:  # its own task, not one of `jobs` (those finish; this one runs while the server does)
            self.watcher = asyncio.get_running_loop().create_task(self._watch())
        except RuntimeError:  # no event loop yet (made outside the server): the server's start() runs it
            self.watcher = None

    async def _watch(self) -> None:
        while True:
            await asyncio.sleep(POLL_SECONDS)
            try:
                await self.tick()
            except Exception:
                log.exception("publishing: the settle check failed")

    async def tick(self) -> None:
        """One look: merges that settled are asked about (a newer request replaces the one waiting) or published on
        their own; a settle waiting for the owner's pull goes ahead once the branch holds GitHub's commits; a waiting
        request that can no longer go is withdrawn."""
        held = self.settling
        if held and held.get("behind") and not self.busy and not self.considering:
            if await asyncio.to_thread(self._caught_up):
                for key in ("behind", "retry_at", "tries"):
                    held.pop(key, None)
                self._save()
                log.info("publishing: the branch holds GitHub's commits now; the settled merges go ahead")
        if self.settled() and not self.considering:
            waiting = self.settling
            self.considering = True
            try:
                outcome, _ = await self._consider(str(waiting.get("run_id") or ""), seed=str(waiting.get("seed") or ""),
                                                  settled=True)
            finally:
                self.considering = False
            if self.settling is waiting:  # (a newer merge meanwhile starts a settle of its own)
                if outcome in ("busy", "unreadable"):
                    # Nothing could be asked yet (GitHub unreadable, a push under way): the merges keep waiting,
                    # kept across a restart, and are looked at again, backing off.
                    tries = int(waiting.get("tries") or 0) + 1
                    waiting.update(tries=tries, retry_at=self.clock() + min(RETRY_MOST, RETRY_FIRST * 2 ** (tries - 1)))
                elif outcome != "behind":  # behind: it waits for the owner's pull (`behind` in its record)
                    self.settling = None  # filed, already waiting, published on its own, or truly nothing to ask
            if outcome in ("nothing", "no_grant"):
                self.replaces = ""  # nothing followed: a later request is news again
            self._save()
        await self.check_stale()

    async def check_stale(self) -> int:
        """A waiting request whose branch or GitHub's tip moved (read locally, as deciding reads them: never the
        network) can only be refused: it is withdrawn, saying why, and a fresh one is queued to follow once the Mason's
        work settles. Returns how many were withdrawn."""
        waiting = [a for a in self.charter.approvals() if a.get("status") == "pending" and a.get("kind") in KINDS]
        if not waiting:
            return 0
        stale = await asyncio.to_thread(self._stale, waiting)
        count = 0
        for approval, reason in stale:
            try:
                self.charter.withdraw(approval["id"], reason)
            except (KeyError, ValueError):
                continue  # decided meanwhile
            log.info("publishing: %s withdrawn (%s)", approval["id"], reason)
            count += 1
            self.replaces = approval["id"]
            self.queue("", "", str(approval.get("requested_by") or "builder"), merged=False)
        if count and self.on_approvals:
            await self.on_approvals()
        return count

    def _caught_up(self) -> bool:
        """A settle waiting for the owner's pull: whether the branch now holds GitHub's tip as this checkout last
        fetched it (git pull fetches, then merges). Local reads only, never the network (a thread)."""
        found = self._locate()
        if found["state"] != "ready":
            return False
        local = self._git("rev-parse", "--verify", "--quiet", f"refs/heads/{found['branch']}^{{commit}}", check=False)
        if self.fake:
            tracking = self.remote.tip
        else:
            tracking = self._git("rev-parse", "--verify", "--quiet",
                                 f"refs/remotes/{found['remote']}/{found['remote_branch']}^{{commit}}", check=False)
        if not local or not tracking:
            return False
        return local == tracking or self._ok("merge-base", "--is-ancestor", tracking, local)

    def _hold(self, run_id: str, agent: str, behind: str = "") -> None:
        """Nothing is filed now, and the merges wait on (DECISIONS 272): for the Mason's work to settle, or, with
        `behind` (GitHub's tip), for the owner's pull to bring GitHub's commits in."""
        if self.settling is None:
            self.queue(run_id, "", agent, merged=False)
        if behind:
            self.settling["behind"] = behind
        else:
            self.settling.pop("behind", None)
        self._save()
        self.start()

    def _stale(self, waiting: list[dict]) -> list[tuple[dict, str]]:
        """The waiting requests a press could only refuse, with why (a thread: local git reads)."""
        found = []
        for approval in waiting:
            payload = approval.get("payload") if isinstance(approval.get("payload"), dict) else {}
            branch, remote, upstream = (str(payload.get(k) or "") for k in ("branch", "remote", "remote_branch"))
            if not _BRANCH.fullmatch(branch) or not _SHA.fullmatch(str(payload.get("sha") or "")):
                continue
            local = self._git("rev-parse", "--verify", "--quiet", f"refs/heads/{branch}^{{commit}}", check=False)
            if not local:
                continue  # the branch can't be read: nothing certain to say
            if self.fake:
                tracking = self.remote.tip
            elif _NAME.fullmatch(remote) and _BRANCH.fullmatch(upstream):
                tracking = self._git("rev-parse", "--verify", "--quiet",
                                     f"refs/remotes/{remote}/{upstream}^{{commit}}", check=False)
            else:
                continue
            if local != payload["sha"]:
                found.append((approval, MOVED.format(branch=branch)))
            elif tracking != str(payload.get("remote_sha") or ""):
                found.append((approval, GITHUB_MOVED))
        return found

    def requester(self, run_id: str = ""):
        """Who asks: the merged run's contractor, or Builder; only while it holds github.publish (built)."""
        run = self.runs.snapshots.get(run_id) if run_id and self.runs is not None else None
        contractor = self.charter.get(str((run or {}).get("contractor_id") or "builder"))
        if contractor is None or not self.charter.active(contractor, PUBLISH):
            return None
        return contractor

    async def consider(self, run_id: str = "", seed: str = "") -> dict | None:
        """Checks GitHub, then files the request that fits: publish when main is ahead, merge GitHub's work in when
        GitHub is ahead; nothing when they match or GitHub can't be read (the About card says why). Returns the
        request waiting for the user afterwards, if one fits."""
        return (await self._consider(run_id, seed))[1]

    async def _consider(self, run_id: str = "", seed: str = "", *, settled: bool = False) -> tuple[str, dict | None]:
        """consider(), saying how it went: "filed", "waiting" (exactly this already waits), "nothing" (main and GitHub
        match), "no_grant" (nobody may ask), "busy" (a push or a merge is under way) or "unreadable" (GitHub or the
        branch couldn't be read): the last two are worth another look later. Where the merges publish on their own
        (publishes_on_its_own, DECISIONS 272) nothing is filed: "published" (`settled`: the Mason's merges settled,
        pushed now), "later" (not settled: the next settle publishes) or "behind" (GitHub has commits the branch lacks:
        the settle waits for the owner's pull)."""
        requester = self.requester(run_id)
        if requester is None:
            return "no_grant", None
        if self.busy in ("pushing", "syncing"):
            return "busy", None
        state = await self.refresh(fetch=True, seed=seed)
        if self.busy in ("pushing", "syncing"):
            return "busy", None
        if state["state"] != "ready" or state["fetch_error"]:
            return "unreadable", None
        own, _ = self.publishes_on_its_own(requester, state)
        if own and state["behind"]:
            # The owner merged pull requests on GitHub and hasn't pulled yet: nothing to ask. Their next
            # `git pull --no-rebase --no-edit` brings them in, and the settle then publishes (tick, _caught_up).
            self._hold(run_id, requester.id, behind=state["remote_sha"])
            log.info("publishing: GitHub has %s %s lacks; nothing published until it is pulled",
                     plural(state["behind"], "commit"), state["branch"])
            return "behind", None
        if own and state["ahead"]:
            if not settled:
                self._hold(run_id, requester.id)
                return "later", None
            return await self._publish_on_its_own(state, requester), None
        common = {"branch": state["branch"], "remote": state["remote"], "remote_branch": state["remote_branch"],
                  "url": state["url"], "repo_name": state["repo_name"], "sha": state["sha"],
                  "remote_sha": state["remote_sha"], "run_id": run_id, "sample": self.fake}
        if state["behind"]:
            kind = SYNC_KIND
            payload = {**common, "behind": state["behind"], "ahead": state["ahead"], "commits": state["incoming"],
                       "files": state["files"], "touches": state["touches"], "warning": state["warning"]}
            summary = f"Merge GitHub's changes into {state['branch']} ({plural(state['behind'], 'commit')})"
        elif state["ahead"]:
            kind = PUBLISH_KIND
            payload = {**common, "ahead": state["ahead"], "commits": state["commits"]}
            summary = f"Publish {state['branch']} to GitHub ({plural(state['ahead'], 'commit')})"
        else:
            return "nothing", None
        approvals = self.charter.approvals()
        pending = [a for a in approvals if a.get("status") == "pending" and a.get("kind") in KINDS]
        for waiting in pending:
            if waiting["kind"] == kind and waiting["payload"].get("sha") == payload["sha"] \
                    and waiting["payload"].get("remote_sha") == payload["remote_sha"]:
                return "waiting", waiting  # exactly this is already waiting
        for approval in pending:
            self.charter.withdraw(approval["id"], REPLACED)
        # The same publish asked again on newer commits (the one it replaces just now, or one withdrawn as stale while
        # the Mason's work settled): the world and the phone don't ring for it a second time (DECISIONS 259). Only a
        # publish replacing a publish of the same branch: a merge of GitHub's work is another question, and always rings.
        earlier = pending + [a for a in approvals if a.get("id") == self.replaces]
        same = [a["id"] for a in earlier if kind == PUBLISH_KIND and a.get("kind") == PUBLISH_KIND
                and (a.get("payload") or {}).get("branch") == payload["branch"]]
        if same:
            payload["replaces"] = same[0]
        approval = self.charter.file(kind, requester, summary, payload)
        self.replaces = ""
        self._save()
        log.info("publishing: %s filed (%s)", approval["id"], summary)
        if self.on_approvals:
            await self.on_approvals()
        return "filed", approval

    async def _publish_on_its_own(self, state: dict, requester) -> str:
        """The settled merges, pushed without a card (DECISIONS 272): exactly the head commit just read, after the
        checks a press runs (fast-forward only, the same upstream, nothing moved). Returns "published", "behind"
        (GitHub turned the push down for newer commits: waiting for the owner's pull), "busy" or "unreadable"."""
        payload = {key: state[key] for key in ("branch", "remote", "remote_branch", "url", "sha", "remote_sha")}
        try:
            found = await asyncio.to_thread(self._check_publish, payload, own=True)
        except PublishBlocked as error:
            log.info("publishing on its own: not now (%s)", error)
            return "busy"
        except PublishError as error:
            log.info("publishing on its own: not now (%s)", error)
            return "unreadable"
        except Exception:
            log.exception("publishing on its own: checking the repository failed")
            return "unreadable"
        tries = int((self.settling or {}).get("tries") or 0)
        self.busy = "pushing"  # before the push starts: a decision in the same tick waits
        ok = await self._push(found, payload["sha"], "", OWN_BY, own={**state, "agent": requester.id},
                              tell_failure=tries == 0)
        if ok:
            return "published"
        return "behind" if (self.settling or {}).get("behind") else "unreadable"

    def withdraw_moot(self) -> int:
        """After a push or a merge: requests filed on commits that no longer match main and GitHub are withdrawn."""
        count = 0
        for approval in self.charter.approvals():
            if approval.get("status") != "pending" or approval.get("kind") not in KINDS:
                continue
            payload = approval.get("payload") or {}
            if payload.get("sha") != self.state["sha"] or payload.get("remote_sha") != self.state["remote_sha"]:
                self.charter.withdraw(approval["id"], MOOT)
                count += 1
        return count

    # ---- deciding ------------------------------------------------------------------------------------------------

    def _checked(self, payload: object, *, click: bool = False) -> tuple[dict, str]:
        """What a decision would act on, re-read now from local refs (no network). Returns the located branch and
        GitHub's tip as this checkout last saw it. Raises PublishBlocked (try again) or PublishError (refused)."""
        if self.busy in ("pushing", "syncing"):  # a check of GitHub under way doesn't stand in the way
            raise PublishBlocked("Already working on GitHub; try again in a moment.")
        if not isinstance(payload, dict) or not isinstance(payload.get("sha"), str) or not _SHA.fullmatch(payload["sha"]) \
                or not isinstance(payload.get("remote_sha"), str) \
                or not (payload["remote_sha"] == "" or _SHA.fullmatch(payload["remote_sha"])):
            raise PublishError("This isn't a request the Hyprtown server would have made, so nothing was done.")
        found = self._locate()
        if found["state"] == "detached" or (payload.get("branch") and found["branch"] != payload.get("branch")):
            raise PublishBlocked(f"Check out {payload.get('branch') or 'the branch'} to do this.")
        if found["state"] != "ready":
            raise PublishError(found["detail"])
        if not click and (found["remote"], found["url"], found["remote_branch"]) != (
                payload.get("remote"), payload.get("url"), payload.get("remote_branch")):
            raise PublishError(f"{found['branch']}'s upstream changed since this was asked, so nothing was done.")
        local = self._git("rev-parse", "--verify", "--quiet", f"refs/heads/{found['branch']}^{{commit}}")
        if local != payload["sha"]:
            raise PublishError(STALE if click else f"{found['branch']} moved on since; nothing was done. "
                                                   "Check GitHub again in About.")
        if self.fake:
            tracking = self.remote.tip
        else:
            tracking = self._git("rev-parse", "--verify", "--quiet",
                                 f"refs/remotes/{found['remote']}/{found['remote_branch']}^{{commit}}", check=False)
        return found, tracking

    def _check_publish(self, payload: object, *, click: bool = False, own: bool = False) -> dict:
        """What a push would act on, re-checked: the same branch, upstream and tips, and a fast-forward. `own`: a push
        on its own of the tips just read (DECISIONS 272), which asks nothing when they moved."""
        found, tracking = self._checked(payload, click=click)
        sha, remote_sha = payload["sha"], payload["remote_sha"]
        if tracking and (tracking == sha or self._ok("merge-base", "--is-ancestor", sha, tracking)):
            raise PublishError("Already on GitHub: nothing to push.")
        if tracking != remote_sha or (remote_sha and not self._ok("merge-base", "--is-ancestor", remote_sha, sha)):
            if click or own:
                raise PublishError(STALE)
            self._spawn(self.consider())
            raise PublishError("GitHub has newer commits since; nothing was pushed. I'll ask you to merge them in.")
        return found

    def _check_sync(self, payload: object, *, click: bool = False) -> dict:
        """The same preconditions for a request and for the user's own click: on the branch, exactly the tips shown,
        nothing merging, a clean tracked copy, no merged world baking. Returns the located branch with what the merge
        would bring in of the charter and the server (authority()), read from the exact commits."""
        found, tracking = self._checked(payload, click=click)
        sha, remote_sha = payload["sha"], payload["remote_sha"]
        if not remote_sha or tracking != remote_sha:
            raise PublishError(STALE if click else
                               "GitHub moved since this was asked; nothing was merged. Check GitHub again in About.")
        if self._ok("merge-base", "--is-ancestor", remote_sha, sha):
            raise PublishError(f"Already merged: {found['branch']} has GitHub's commits.")
        under_way = [name for name in ("MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD")
                     if self._ok("rev-parse", "-q", "--verify", name)]
        if under_way:
            raise PublishBlocked(f"Your repository is in the middle of a {under_way[0].split('_')[0].lower()} "
                                 "(git status says more). Finish or abort it, then try again.")
        # A rebase or `git am` stopped part way may leave the branch checked out and the tracked copy clean.
        for folder in ("rebase-merge", "rebase-apply"):
            if (self.repo / self._git("rev-parse", "--git-path", folder)).exists():
                raise PublishBlocked("Your repository is in the middle of a rebase or git am (git status says more). "
                                     "Finish or abort it, then try again.")
        dirty = self._git("status", "--porcelain", "--untracked-files=no")
        if dirty:
            raise PublishBlocked(f"Your working copy has uncommitted changes ({plural(len(dirty.splitlines()), 'file')}). "
                                 "Commit or stash them, then try again.")
        if self.runs is not None and any((run.get("merge") or {}).get("baking") for run in self.runs.snapshots.values()):
            raise PublishBlocked("The world is being built with a merged change; try again when it's done.")
        paths = self._incoming_paths(sha, remote_sha)
        # The outcome's words come from every path, not the few shown.
        return {**found, **authority(paths), "said": authority(paths, done=True)["warning"]}

    def _decide(self, check: Callable[[], dict]) -> dict:
        """A handler's checks, recorded whatever goes wrong: Charter.resolve records only these two."""
        try:
            return check()
        except PublishBlocked as error:
            raise RetryLater(str(error)) from None
        except PublishError as error:
            raise ProposalError(str(error)) from None
        except (RetryLater, ProposalError):
            raise
        except Exception as error:  # OSError, a timeout, anything: recorded, never escaping unrecorded
            log.exception("publishing: checking the repository failed")
            raise ProposalError(f"Couldn't check the repository: {scrub(error, 200)}") from None

    def approve_publish(self, approval: dict) -> None:
        """The user approved a publish (world or phone): exactly payload.sha goes to GitHub, fast-forward only."""
        payload = approval["payload"]
        found = self._decide(lambda: self._check_publish(payload))
        self.busy = "pushing"  # before the task exists: a second decision in the same tick waits
        approval["outcome"] = {"state": "running", "summary": "Pushing…", "started_at": now()}
        self._spawn(self._push(found, payload["sha"], approval["id"], approval.get("decided_by", "you")))

    def approve_sync(self, approval: dict) -> None:
        """The user approved merging GitHub's commits into their branch: a merge, never a rebase."""
        payload = approval["payload"]
        found = self._decide(lambda: self._check_sync(payload))
        self.busy = "syncing"
        approval["outcome"] = {"state": "running", "summary": "Merging…", "started_at": now()}
        self._spawn(self._sync(found, payload["sha"], payload["remote_sha"], approval["id"],
                               approval.get("decided_by", "you"), run_id=str(payload.get("run_id") or "")))

    async def handle(self, message: dict) -> dict | None:
        """The world's requests. refresh: check GitHub. publish / sync: the user's own click on exactly the commits
        the card showed ({"sha", "remote_sha"}), pushing that commit or merging GitHub's in, under the same checks as
        an approved request; a mismatch or a precondition not met refuses and returns the card refreshed with the
        reason. No approval is filed for a click: the click is the user's decision."""
        action = message.get("action")
        if action == "refresh":
            if not self.busy:
                self._spawn(self.refresh(fetch=True))
            return None
        if action in ("publish", "sync"):
            payload = {"sha": message.get("sha"), "remote_sha": message.get("remote_sha"),
                       "branch": self.state.get("branch", "")}
            check = self._check_publish if action == "publish" else self._check_sync
            try:
                found = check(payload, click=True)
            except Exception as error:
                if not isinstance(error, PublishError):
                    log.exception("publishing: checking the repository failed")
                reason = str(error) if isinstance(error, PublishError) else f"Couldn't check the repository: {scrub(error, 200)}"
                await self.refresh(fetch=False)
                return {**self.snapshot(), "notice": reason}
            if action == "publish":
                self.busy = "pushing"
                self._spawn(self._push(found, payload["sha"], "", "you"))
            else:
                self.busy = "syncing"
                self._spawn(self._sync(found, payload["sha"], payload["remote_sha"], "", "you"))
            await self.publish(self.snapshot())
            return None
        return {**self.snapshot(), "notice": "Unknown request."}

    # ---- the work ------------------------------------------------------------------------------------------------

    def _remember(self, record: dict) -> None:
        if self.history and self.history[-1].get("id") == record.get("id"):
            self.history[-1] = record
        else:
            self.history.append(record)
        del self.history[:-KEEP_HISTORY]
        self._save()

    async def _finish(self, approval_id: str, record: dict, outcome_state: str, summary: str) -> None:
        record.update(state=outcome_state, detail=summary, finished_at=now())
        self._remember(record)
        if approval_id:
            approval = next((a for a in self.charter.approvals() if a.get("id") == approval_id), None)
            started = (approval or {}).get("outcome", {}).get("started_at", record["at"])
            self.charter.record_outcome(approval_id, {"state": outcome_state, "summary": summary,
                                                      "started_at": started, "finished_at": record["finished_at"]})
            if self.on_approvals:
                await self.on_approvals()

    async def _push(self, found: dict, sha: str, approval_id: str, by: str, *, own: dict | None = None,
                    tell_failure: bool = True) -> bool:
        """Pushes exactly `sha`, fast-forward only. `own`: a push on its own (DECISIONS 272), the state it was read
        from (its commits, its agent): told as a tell notice afterwards, a failure only when `tell_failure`. Returns
        whether GitHub took it."""
        branch, remote, upstream = found["branch"], found["remote"], found["remote_branch"]
        record = {"id": approval_id or f"{'own' if own else 'click'}-{now()}", "action": "publish", "by": by,
                  "sha": sha[:8], "state": "running", "detail": "Pushing…", "at": now()}
        if own is not None:
            record["commits"] = int(own.get("ahead") or 0)
        self._remember(record)
        behind = False
        try:
            await self.publish(self.snapshot())
            if self.fake:
                self.remote.tip = sha
                ok, summary = True, f"Pushed: {sha[:8]} is on the made-up GitHub now. {OFFLINE}"
            else:
                result = await asyncio.to_thread(self.runner, ["push", "--porcelain", remote,
                                                               f"{sha}:refs/heads/{upstream}"],
                                                 self.repo, NET_TIMEOUT, network=True)
                output = f"{result.stdout}\n{result.stderr}"
                ok = result.returncode == 0
                if ok:
                    summary = f"Pushed: {sha[:8]} is on GitHub now."
                elif _BEHIND.search(output):
                    behind = True
                    summary = OWN_BEHIND if own is not None else \
                        "GitHub has newer commits; nothing was pushed. I'll ask you to merge them in."
                else:
                    summary = f"GitHub refused the push: {scrub(result.stderr or result.stdout or 'git push failed')}"
        except subprocess.TimeoutExpired:
            ok, summary = False, (f"GitHub didn't answer within {NET_TIMEOUT:g} seconds, so git was stopped; whether "
                                  "the push arrived shows at the next check.")
        except asyncio.CancelledError:
            self.busy = ""
            raise
        except Exception as error:
            log.exception("publishing: the push failed")
            ok, summary = False, f"Couldn't push: {scrub(error)}"
        finally:
            if self.busy == "pushing":
                self.busy = ""
        await self._finish(approval_id, record, "done" if ok else "failed", summary)
        await self.refresh(fetch=False)
        if ok:
            self.withdraw_moot()
            if self.on_approvals:
                await self.on_approvals()
        if own is not None:
            if ok or tell_failure:
                self._tell_own(ok, summary, sha, own)
        else:
            self._tell(f"Published {branch} to GitHub" if ok else "Couldn't publish to GitHub", summary, upstream,
                       link=ok and not self.fake)
        if behind:
            await self.consider()
        return ok

    async def _sync(self, found: dict, sha: str, remote_sha: str, approval_id: str, by: str, run_id: str = "") -> None:
        branch = found["branch"]
        record = {"id": approval_id or f"click-{now()}", "action": "sync", "by": by, "sha": remote_sha[:8],
                  "state": "running", "detail": "Merging…", "at": now()}
        self._remember(record)
        ok = False
        try:
            await self.publish(self.snapshot())
            fast_forward = await asyncio.to_thread(self._ok, "merge-base", "--is-ancestor", sha, remote_sha)
            argv = (["merge", "--ff-only", "--quiet", remote_sha] if fast_forward else
                    ["merge", "--no-ff", "--no-edit", "--quiet", "-m", f"Merge GitHub's {branch}", remote_sha])
            result = await asyncio.to_thread(self.runner, argv, self.repo, None)
            if result.returncode == 0:
                ok = True
                how = "fast-forward" if fast_forward else "a merge commit"
                summary = f"Merged GitHub's changes into {branch} ({how})."
                if found.get("said"):
                    summary += " " + found["said"]
            else:
                summary = await asyncio.to_thread(self._undo, branch, sha, found, result)
        except asyncio.CancelledError:
            self.busy = ""
            raise
        except Exception as error:
            log.exception("publishing: the merge failed")
            summary = f"Couldn't merge: {scrub(error)}. Check {branch} with git status."
        finally:
            if self.busy == "syncing":
                self.busy = ""
        if self.fake:
            summary += f" {OFFLINE}"
        await self._finish(approval_id, record, "done" if ok else "failed", summary)
        state = await self.refresh(fetch=False)
        if ok:
            self.withdraw_moot()
            if self.on_approvals:
                await self.on_approvals()
            body = summary
            asked, outcome = None, ""
            if state.get("state") == "ready" and state.get("ahead") and not state.get("behind"):
                # main now holds GitHub's work and its own: publishing it is the next step, asked like any other (or,
                # where the Mason's merges publish on their own, the next settle publishes it: DECISIONS 272).
                outcome, asked = await self._consider(run_id)
            ahead = self.state.get("ahead", 0) if asked else state.get("ahead", 0)
            if outcome == "later":
                body += (f" Your {plural(ahead, 'commit')} aren't on GitHub yet: they publish on their own once the "
                         "Mason's work settles.")
            elif outcome == "behind":
                body += (" GitHub has moved on again meanwhile: once you pull its newer commits in, the Mason's merges "
                         "publish on their own.")
            elif asked is not None and asked.get("kind") == PUBLISH_KIND:
                body += f" Your {plural(ahead, 'commit')} aren't on GitHub yet: a request to publish them is waiting."
            elif asked is not None:
                body += " GitHub has moved on again meanwhile: a request to merge its newer commits is waiting."
            elif ahead:
                body += f" Your {plural(ahead, 'commit')} aren't on GitHub yet: Publish in About → GitHub."
            self._tell(f"Merged GitHub's changes into {branch}", body, found["remote_branch"])
        else:
            self._tell("Couldn't merge GitHub's changes", summary, found["remote_branch"])

    def _undo(self, branch: str, sha: str, found: dict, result: subprocess.CompletedProcess) -> str:
        """A merge git didn't finish: undone when one was started, and said plainly either way."""
        reason = scrub(result.stderr or result.stdout or "git merge failed", 200)
        manual = f"git merge {found['remote']}/{found['remote_branch']}"
        if self._ok("rev-parse", "-q", "--verify", "MERGE_HEAD"):
            aborted = self.runner(["merge", "--abort"], self.repo, None).returncode == 0
            if aborted:
                return (f"GitHub's changes don't merge cleanly with {branch}, so nothing was merged (the merge was "
                        f"undone). Merge them yourself in a terminal: {manual}.")
            return (f"GitHub's changes don't merge cleanly with {branch}, and undoing the merge failed: {branch} was "
                    "left mid-merge. Finish it, or run git merge --abort in a terminal.")
        head = self._git("rev-parse", "HEAD", check=False)
        clean = not self._git("status", "--porcelain", "--untracked-files=no", check=False)
        if head == sha and clean:
            return f"Git refused to merge before starting, so nothing changed: {reason}"
        return (f"The merge stopped part way ({reason}); {branch} was left mid-merge. Finish it, or run "
                "git merge --abort in a terminal.")

    def _tell_own(self, ok: bool, summary: str, sha: str, own: dict) -> None:
        """A push made on its own, told as a tell notice in the world (presence.find_owner: its agent, or Genesis,
        brings the line; the phone while the owner is away), or by the relay alone where there is no presence."""
        count = int(own.get("ahead") or 0)
        where = "the made-up GitHub" if self.fake else "GitHub"
        if ok:
            line = f"Published {plural(count, 'commit')} to {where}" + (" (offline test)" if self.fake else "") + "."
            shown = [f"{c.get('sha', '')} {c.get('subject', '')}" for c in own.get("commits") or []
                     if isinstance(c, dict)]
            body = "\n".join(shown + ([f"… and {count - len(shown)} more"] if count > len(shown) else []))
        else:
            line, body = f"Couldn't publish to {where}: {scrub(summary, 160)}", ""
        if self.presence is not None:
            try:
                self.presence.find_owner(str(own.get("agent") or "builder"), line, None, urgency="normal",
                                         source="publish", ref=sha[:8], phone={"title": line, "body": body},
                                         class_="tell")
                return
            except Exception:  # telling is extra; the push is recorded either way
                log.exception("publishing: the notice failed")
                return
        self._tell(line.rstrip("."), body or summary, str(self.state.get("remote_branch") or ""), link=ok and not self.fake)

    def _tell(self, title: str, body: str, remote_branch: str, link: bool = False) -> None:
        """Genesis passes the result on to the phone while the user is away (relay.notify decides). The link opens
        the branch on GitHub, which may be named differently from the local one."""
        if self.relay is None:
            return
        url = self.state.get("url", "")
        button = {"text": "Open on GitHub", "url": f"{url}/commits/{remote_branch}"} if link and url else None
        try:
            self.relay.notify("genesis", title, body, link=button)
        except Exception:  # telling is extra; the outcome is recorded either way
            log.exception("publishing: the notice failed")
