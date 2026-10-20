"""The Lab's passing changes go into the data project on their own, then it says so, and one press (or "Analyst, undo
that") takes a change back out (DECISIONS 161). Builder's automerge.py, for the Lab: the same rule, no pictures.

Why: a Lab change that passes every check is applied on its own, with Undo, rather than waiting on a final review
card; work that never lands in the project is wasted.

When a Lab run hands its change over (LabTaskRun.finish -> LabRunner.request_review), refusal() decides whether it may
merge without asking. All of these, or it asks in Approvals exactly as before (lab.merge):
- the charter: the Lab lead holds AUTO_MERGE ("Applies its project changes", data/charter.json) at Do and tell me, so
  Charter.decide() says it acts. At any other level, or without the grant, every merge asks; the Permissions page
  lowers it;
- the checks: the project's checks really ran (not the offline stand-in), every one of them is there (Python
  compiles, no private names in committed files, the project's tests, findings filled) and every one passed;
- the files: the committed change stays inside what Lab tasks may change (workspace.project_check_range: the
  project's scripts, write-ups, docs and tests; never data/, outputs/, CLAUDE.md, .gitignore, private files or a
  link), which workspace.project_merge checks once more at the merge itself.

Then, before the run says it has finished (LabAutoMerger.run, so a Job's outcome sees it):
1. The merge: the lab.merge request is filed as usual and resolved by the charter (decided_by "charter",
   Charter.resolve), through the same LabRunner.approve_merge as an owner's press: the exact commit, the range
   re-checked, the owner's branch, refused while their checkout has uncommitted changes or another branch out; the
   kept result files copied into the project's gitignored outputs/. Never pushed. A merge that can't happen now
   stays waiting in Approvals with the reason, and a report says so; but uncommitted changes in the owner's checkout
   (their own Claude Code session's work) only queue it: they're told once that it's waiting for their checkout to be
   clean, and retry_blocked() (every 30 s and on each job's end, server.py) applies it as soon as it is.
2. The telling: the report charter.resolve posts is rewritten in fixed words from the record (never the task's title,
   which can name real entities: the summaries say only "your data project") and carries the run and Undo; outside a
   Job the Lab lead comes to say so (presence.find_owner; the phone's line names nothing). Inside a Job the job's
   outcome says it (jobs.run_result, with the commit and Undo on the Jobs board).

Undo (undo()): only for a change merged on its own, from the report card, the Work tab, the Jobs board or by voice to
the Lab lead (automerge.asks_undo): one new commit on the owner's branch that puts the change's own files back as they
were (workspace.undo_merge; refused, changing nothing, on a dirty checkout, another branch or later commits on the same
lines). The result files it copied into outputs/ stay (gitignored results; the scripts write them again).
"""
from __future__ import annotations

import asyncio
import logging
from datetime import datetime, timezone

from . import presence, reports
from . import workspace as ws_module
from .automerge import DIRTY, asks_undo, blocked_by_dirt, checkout_clean
from .checks import changed_paths
from .workspace import MergeBlocked, PolicyError

log = logging.getLogger("agora")

# The capability whose level lets a finished Lab change merge without asking (data/charter.json, the owner's grant).
AUTO_MERGE = "project.merge"
# The project's checks (lab_checks.ProjectChecks): a change merges on its own only when each of them ran and passed.
REQUIRED_CHECKS = ("Python compiles", "No private names", "Project tests", "Findings filled")


def now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def refusal(charter, contractor, repo, review: dict, job: str = "", entry: dict | None = None,
            desk: dict | None = None) -> str:
    """"" when this reviewed Lab change may merge without asking; else why it asks, in plain words. `job`: the job the
    run is a step of, whose card may grant “Applies its project changes” for its life (Charter.job_grant). `entry` and
    `desk`: another project desk's workspace rules and entry (projects.py, DECISIONS 176); the Lab's by default, whose
    required checks are REQUIRED_CHECKS."""
    from .lab import registered
    from .projects import required_checks
    if contractor is None or charter.decide(contractor, AUTO_MERGE, job=job).outcome != "act":
        return "its changes ask you (its “Applies its project changes” isn't at Do and tell me)"
    checks = review.get("checks") if isinstance(review.get("checks"), dict) else {}
    steps = [step for step in checks.get("steps") or [] if isinstance(step, dict)]
    if checks.get("fake") or not steps:
        return "the project's checks didn't really run"
    required = required_checks(desk) if desk is not None else REQUIRED_CHECKS
    missing = [name for name in required if name not in {step.get("name") for step in steps}]
    if missing:
        return "not every check ran (" + ", ".join(missing) + ")"
    # A step that failed only as it already did on the base commit (lab_checks, DECISIONS 217) is not this change's.
    if not checks.get("passed") or not all(step.get("passed") or step.get("on_main") for step in steps
                                           if step.get("name") in required):
        return "a check didn't pass"
    if not review.get("base") or not review.get("sha"):
        return "the change has no commit to merge"
    entry = entry if entry is not None else registered()
    if entry is None:
        return "the project isn't on the workspace allowlist"
    try:
        problems = ws_module.project_check_range(entry, repo, review["base"], review["sha"])
    except Exception as error:  # git can't say: ask
        return f"its files couldn't be checked ({error})"
    if problems:
        return "it touches files Lab tasks may not change: " + ", ".join(problems[:5])
    try:
        reaching = ws_module.project_denied_code(repo, review["base"], review["sha"])
    except Exception as error:  # git can't say: ask
        return f"its code couldn't be checked ({error})"
    if reaching:  # security fix A (DECISIONS 168): network, programs or evaluated code ask once
        # Unless it only downloads, from the sites the owner allowed this desk (network.allow, DECISIONS 211).
        allow = tuple(((desk or {}).get("network") or {}).get("allow") or ())
        offsite: list[str] = []
        if allow:
            try:
                offsite = ws_module.offsite(repo, review["base"], review["sha"], allow)
            except Exception as error:  # git can't say: ask
                offsite = [f"its sites couldn't be checked ({error})"]
            if not offsite:
                return ""
        npm = sum(1 for line in reaching if "“" not in line)  # workspace.npm_changes (DECISIONS 205)
        what = ["its code reaches the network, runs programs or evaluates code"] if npm < len(reaching) else []
        what += ["it changes its npm packages or scripts"] if npm else []
        return (", and ".join(what) + ", which you check once before it goes in: "
                + "; ".join(reaching[:5])
                + (" (beyond your allowed sites: " + "; ".join(offsite[:4]) + ")" if offsite else ""))
    return ""


def sites_to_allow(repo, review: dict, desk: dict | None) -> list[str]:
    """The sites an owner's desk's change names beyond its allowed sites, when they are the only reason it asks (its
    other code only downloads, nothing is built from parts, no program or npm change): what "Approve and allow these
    sites for this desk" would add (DECISIONS 222). [] otherwise, for the Lab or a shipped desk, or past the list's
    size."""
    from .projects import MOST_SITES, SITE
    if desk is None or desk.get("shipped") or not review.get("base") or not review.get("sha"):
        return []
    allow = tuple((desk.get("network") or {}).get("allow") or ())
    hosts: list[str] = []
    try:
        why = ws_module.offsite(repo, review["base"], review["sha"], allow, hosts=hosts)
    except Exception:  # git can't say: no offer, the card still asks
        return []
    if len(why) != 1 or not hosts or not all(SITE.match(host) for host in hosts) \
            or len(allow) + len(hosts) > MOST_SITES:
        return []
    return hosts


def _plural(count: int, word: str) -> str:
    return f"{count} {word}{'s' if count != 1 else ''}"


class LabAutoMerger:
    """The Lab runner's half of merging on its own: the charter's merge, the telling and Undo."""

    def __init__(self, runner):
        self.runner = runner
        self.lock = asyncio.Lock()  # one merge or undo at a time: they move the owner's branch

    def refusal(self, contractor, review: dict, run: dict | None = None) -> str:
        charter = self.runner.charter
        return refusal(charter, contractor, self.runner.repo, review, job=charter.step_job((run or {}).get("approval_id")),
                       entry=self.runner.registered(), desk=self.runner.desk)

    # ---- merging on its own --------------------------------------------------------------------------------------

    async def run(self, run_id: str, in_job: bool = False) -> str:
        """Merge the run's reviewed change on its own; returns the run's last words (what happened, or why it waits)."""
        try:
            async with self.lock:
                return await self._run(run_id, in_job)
        except Exception:  # the change still waits: file it for the owner rather than lose it
            log.exception("merging lab run %s on its own failed", run_id)
            run = self.runner.runs.snapshots.get(run_id) or {}
            contractor = self.runner.charter.get(str(run.get("contractor_id", "")))
            filed = any(a["kind"] == "lab.merge" and a["payload"].get("run_id") == run_id
                        for a in self.runner.charter.approvals())
            if contractor and run.get("review") and not filed:
                self.runner.file_merge(run, contractor, run["review"])
                await self.runner.on_approvals()
            return "It couldn't be applied on its own (an error in the Hyprtown server), so it waits for your review in " \
                   "Approvals."

    async def _run(self, run_id: str, in_job: bool) -> str:
        runner = self.runner
        run = runner.runs.snapshots[run_id]
        review = run["review"]
        contractor = runner.charter.get(run["contractor_id"])
        name = contractor.name if contractor else run["contractor_id"]
        words = runner.words
        approval = runner.file_merge(run, contractor, {**review, "auto": True})
        # Asked again now: the owner may have lowered the level since the run handed its change over.
        why = self.refusal(runner.charter.get(run["contractor_id"]), review, run)
        if why:
            log.info("lab run %s asks after all: %s", run_id, why)
            await runner.on_approvals()
            return f"Waiting for your review in Approvals: {why}."
        approval = runner.charter.resolve(approval["id"], "approve", decided_by="charter")
        await runner.merge_emitted(run_id)
        if approval["status"] == "pending" and DIRTY in str(approval.get("error", "")):
            # Their own work in progress: queued, said once, applied by retry_blocked() once the checkout is clean.
            reports.post(run["contractor_id"], AUTO_MERGE,
                         f"{name}'s change to {words} passed every check and is waiting for your checkout "
                         "to be clean: it has uncommitted changes, so it goes in on its own as soon as you commit or "
                         "stash them.", approval_id=approval["id"])
            await runner.on_approvals()
            return ("Waiting for your checkout to be clean: every check passed, and it goes into your project on its "
                    "own as soon as your uncommitted changes are committed or stashed.")
        if approval["status"] != "approved":
            waits = approval["status"] == "pending"
            reason = " ".join(str(approval.get("error") or "").split())[:300]
            reports.post(run["contractor_id"], AUTO_MERGE,
                         f"{name} couldn't apply its change to {words} on its own: {reason}"
                         + (" It waits for you in Approvals." if waits else ""), approval_id=approval["id"])
            await runner.on_approvals()
            return (f"Not applied on its own: {reason}" + (" It waits for your review in Approvals." if waits else ""))
        return await self.told(run_id, approval, in_job)

    async def retry_blocked(self) -> int:
        """Changes queued while the owner's checkout had uncommitted work: applied now if it is clean, each with the
        same checks asked again (refusal()). Returns how many went in."""
        runner = self.runner
        waiting = [a for a in blocked_by_dirt(runner.charter, "lab.merge") if runner.owns(a["payload"])]
        if not waiting or not await asyncio.to_thread(checkout_clean, runner.repo):
            return 0
        applied = 0
        async with self.lock:
            for approval in waiting:
                run_id = str(approval["payload"].get("run_id", ""))
                run = runner.runs.snapshots.get(run_id)
                if not run or not run.get("review") or (run.get("merge") or {}).get("status") == "merged":
                    continue
                if self.refusal(runner.charter.get(run["contractor_id"]), run["review"]):
                    continue  # it asks after all: the owner's card stays
                approval = runner.charter.resolve(approval["id"], "approve", decided_by="charter")
                await runner.merge_emitted(run_id)
                if approval["status"] == "approved":
                    applied += 1
                    await self.told(run_id, approval, in_job=False)  # its job, if any, has ended: the Lab tells
        return applied

    async def told(self, run_id: str, approval: dict, in_job: bool) -> str:
        """The report (and, outside a Job, the walk) for a change that went in on its own; returns the run's words."""
        runner = self.runner
        run = runner.runs.snapshots[run_id]
        review = run["review"]
        contractor = runner.charter.get(run["contractor_id"])
        name = contractor.name if contractor else run["contractor_id"]
        merge = run.get("merge") or {}
        stat = review.get("stat") or {}
        files = len(stat.get("files") or [])
        copied = merge.get("outputs") or []
        words = runner.words
        text = (f"{name} applied its change to {words} on its own: every project check passed ("
                f"{runner.checks_words}) and it changed only {runner.files_words} ({_plural(files, 'file')}, "
                f"+{stat.get('added', 0)} "
                f"−{stat.get('removed', 0)}). Merged into {merge.get('into', 'your branch')} as commit "
                f"{str(merge.get('sha', ''))[:8]}"
                + (f"; {_plural(len(copied), 'result file')} copied into {runner.results}" if copied else
                   f"; 0 result files copied into {runner.results} ({merge['outputs_missing']})"
                   if merge.get("outputs_missing") else "")
                + ". Nothing was pushed. Undo puts it back.")
        report_id = approval.get("report_id") or reports.post(run["contractor_id"], AUTO_MERGE, text,
                                                              approval_id=approval["id"])
        reports.update(report_id, text=text, run_id=run_id, undo={"state": "available", "detail": ""})
        await runner.on_approvals()
        if contractor is not None and not in_job:  # in a Job, the job's outcome says it (and finds the owner)
            line = (f"I applied a change to {words} on my own (commit {str(merge.get('sha', ''))[:8]} on "
                    f"{merge.get('into', 'your branch')}). It's on its card; say “undo that” to take it out.")
            try:
                presence.find_owner(contractor.id, line, {"kind": "run", "id": run_id}, source="lab_merge", ref=run_id,
                                    phone={"title": line, "body": "", "undo": run_id})
            except Exception:  # telling is best effort: the report is in the inbox either way
                log.exception("finding the owner about lab run %s failed", run_id)
        return (f"Applied to your project on its own: every check passed and it changed only what its tasks may "
                f"change. Merged into {merge.get('into', 'your branch')} as commit {str(merge.get('sha', ''))[:8]}; "
                "nothing was pushed. Undo puts it back.")

    # ---- undo ----------------------------------------------------------------------------------------------------

    def latest(self, contractor_id: str) -> dict | None:
        """The Lab lead's newest change merged on its own that is still in (not undone)."""
        runs = [run for run in self.runner.runs.snapshots.values()
                if run.get("contractor_id") == contractor_id and run.get("source") == "lab"
                and (run.get("merge") or {}).get("auto")]
        runs.sort(key=lambda run: str(run.get("finished_at") or run.get("started_at") or ""))
        return runs[-1] if runs and runs[-1]["merge"].get("status") == "merged" else None

    async def by_words(self, contractor, text: str) -> str | None:
        """The owner said "undo that" to the Lab lead: undo its newest change merged on its own and return what it says
        back (fixed words, no title); None when that isn't what was said or there is nothing to undo."""
        if contractor is None or not asks_undo(text, contractor.name):
            return None
        words = self.runner.words
        run = self.latest(contractor.id)
        if run is None:
            return None
        try:
            merge = await self.undo(run["id"], by="voice")
        except PolicyError as error:
            return f"I couldn't undo my last change to {words}: {error}"
        return (f"Undone: my last change to {words} is out of {merge['undo'].get('into', 'your branch')} again "
                "(a new commit puts its files back as they were). The result files it copied into outputs/ stay.")

    async def undo(self, run_id: str, by: str = "you") -> dict:
        """Take a Lab change merged on its own back out (PolicyError, with why, when it can't). Returns the run's merge."""
        async with self.lock:
            return await self._undo(run_id, by)

    async def _undo(self, run_id: str, by: str) -> dict:
        runner = self.runner
        run = runner.runs.snapshots.get(run_id) or {}
        merge = dict(run.get("merge") or {})
        if not merge.get("auto"):
            raise PolicyError("Only a change merged on its own has Undo; ask the Lab lead to take anything else out.")
        if merge.get("status") == "undone":
            raise PolicyError("That change is already undone.")
        if merge.get("status") != "merged" or not merge.get("before") or not merge.get("sha"):
            raise PolicyError("That change isn't merged, so there is nothing to undo.")
        review = run.get("review") or {}
        paths = await asyncio.to_thread(changed_paths, runner.repo, review.get("base", ""), review.get("sha", ""))
        if not paths:
            raise PolicyError("Which files that change touched can't be told any more, so it can't be undone here.")
        contractor = runner.charter.get(run.get("contractor_id", ""))
        who = contractor.name if contractor else "the Lab lead"
        try:
            result = await asyncio.to_thread(ws_module.undo_merge, runner.repo, merge["before"], merge["sha"], paths,
                                             run.get("title", ""), who)
        except MergeBlocked:
            raise
        except ws_module.subprocess.CalledProcessError as error:
            log.warning("undoing %s: git failed (%s)", run_id, error)
            raise PolicyError("Git was busy with the project, so nothing changed. Press Undo again in a moment.") from None
        merge.update(status="undone", undo={"sha": result["sha"], "into": result["into"], "by": by, "at": now()},
                     detail=f"Undone: a new commit on {result['into']} puts its files back as they were. The result "
                            "files it copied into outputs/ stay.")
        await runner.runs.emit(run, {"type": "run.merge", "merge": merge})
        words = (f"You undid it ({'by voice' if by == 'voice' else 'Undo'}): commit {result['sha'][:8]} puts its files "
                 "back as they were.")
        for item in reports.recent(reports.KEEP):
            if item.get("run_id") == run_id:
                text = str(item.get("text", "")).replace(" Undo puts it back.", "")
                reports.update(item["id"], text=f"{text} {words}", undo={"state": "undone", "detail": words})
                break
        await runner.on_approvals()
        return merge
