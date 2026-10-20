"""The work ruler (docs/plans/work-model-v2.md §6): how goals actually went, measured from the records, per agent and
overall. Run before and after each work-model-v2 PR so every change is measured on the same ruler.

    uv run --project sidecar python tools/work_ruler.py                      # everything kept
    uv run --project sidecar python tools/work_ruler.py --since 2026-10-08   # from a day (UTC), --until to end one
    uv run --project sidecar python tools/work_ruler.py --json

Read-only and free: it reads AGORA_HOME (default ~/.agent-agora) and changes nothing; no model calls, no server.

What it reads and how it counts:
- A *goal* is one board item's work (all jobs posted to the same item), or a job of its own when it has no item. Since
  DECISIONS 215 a goal is one job whose passes go again under it; older goals were several jobs on one item.
- *Runs per goal*: runs that counted (jobs.py `counted`) across the goal's jobs, for goals that ended and ran at all
  (a job across agents that only coordinated its steps has no runs of its own; each step is its own goal).
- *Done on the first run*: the goal ended done with one run. "Checked" means the grader verified its item; a goal
  from before the board (13 Oct) had no separate check, so its done is its verdict.
- *Done on the first ask* (DECISIONS 260): a goal is *re-asked* when the owner's next request to the same agent came
  within 2 hours of the goal ending and either changed any of the same files (the jobs' outcome `files` and their
  runs' proof files; docs, tests and Godot's .uid files aside, which unrelated changes share) or else shares 40% or
  more of its words with it. A request is a job carrying the owner's words
  (`asked_in`: asked directly, or relayed by Genesis); a job an agent started on its own has none and is skipped. The
  words compared: the request's title and owner words against the goal's titles and owner words, stop words dropped,
  over the request's own words. A re-ask joins the ask before it, so a chain of re-asks is one ask; an ask was done on
  the first ask when it ended done and wasn't re-asked. One that ended under 2 hours ago can't be judged yet: it
  counts as not re-asked and is shown as too recent. Work's title-likeness (`work.gd` `alike`) folds none of the
  16 Oct dark-room jobs, so it isn't used here.
- *Cards*: approvals the owner pressed (decided by "you"), minus the ones that send, spend, delete, publish or raise a
  permission; *changes that went in*: merge approvals that were approved (by the owner or on their own).
- *Card waits*: from filed to the owner's press, for every card the owner decided (a card still waiting counts up to
  now under "waiting by reason"). p90 is nearest-rank.
- *Notices*: finds (walk-overs, toasts, the Missed list, the phone texts they became) and cards texted to the phone
  (telegram.json's sent cards; only their ids and times are read), tied to a goal through their job, run, watch or
  item. *Needless*: a find withdrawn (`status` "withdrawn") before any surface showed it (no `shown_at`, nor a
  `delivered_at` or `ack`); counted apart, and among the notices too.
- *Waiting by reason*: cards by kind; the job's own paused time (daily runs, the subscription's limit, a run's
  approval: the job keeps one total, not its reasons); a done held for the grader (board entries). One stretch of time
  can have two reasons at once (a More room card while the grader is held), so the reasons don't add up to a total.
"""
import argparse
import json
import math
import os
import statistics
import sys
from datetime import datetime, timezone
from pathlib import Path

# Kinds of card that leave the machine or raise a permission: these stay cards in every design.
OUTWARD = {"repo.publish", "repo.sync", "github.publish",  # publish
           "mail.unsubscribe", "mail.tidy", "mail.archive", "mail.draft",  # send / change the owner's mail
           "genesis.act",  # something the owner asked for, done outward as their own request
           "contractor.create", "contractors.create", "project.add", "project.new"}  # a new helper / repository grant
MERGES = {"task.merge", "lab.merge", "run.merge", "project.merge", "world.merge"}
ENDS = {"done", "stuck", "failed", "out_of_limits", "stopped", "rejected"}  # jobs.ENDS
KINDS = {"task.merge": "review a change", "lab.merge": "review a change", "board.extend": "More room",
         "task.start": "start a run", "lab.start": "start a run", "job.start": "start a job",
         "repo.publish": "publish", "project.new": "new project"}
OWNER = "you"
ALL = "all"
JOBS_KEPT = 60  # jobs.KEEP: the job list drops its oldest beyond this
# A re-ask: the owner's next request to the same agent this soon after a goal ended, about the same thing.
REASK_WINDOW = 2 * 3600.0
REASK_WORDS = 0.4  # of the request's words, shared with the goal's, once STOP_WORDS are dropped
# Words that say nothing about what was asked; the agents' names too, as a relayed ask names its agent
# ("Go tell mason").
STOP_WORDS = frozenset("""a an the and or but nor so if then than that this these those there here to of in on at by
    for from with into onto about as per via i me my we our us you your it its they them their he she his her is are
    was were be been being am do does did done have has had will would can could should shall may might must not no
    yes ok okay pls please just also too very really still even what which who whom when where why how all any some
    each more most less u go tell ask want need owner owners genesis mason mailman librarian analyst""".split())
REASK_RULE = ("re-asked: the owner's next request to the same agent (a job carrying their words, asked_in) came within "
              "2 h of the goal ending and changed any of the same files (outcome and run proof files; not docs, tests or "
              ".uid files), or else 40% or "
              "more of its words (title and owner words, stop words dropped) are the goal's (titles and owner words); "
              "a re-ask joins the ask before it, and an ask was done on the first ask when it ended done and wasn't "
              "re-asked")
NEEDLESS = "withdrawn"  # a find's status once its subject settled (handback/notices, DECISIONS 256)


def parse(value: object) -> float | None:
    try:
        stamp = datetime.fromisoformat(str(value).replace("Z", "+00:00"))
    except ValueError:
        return None
    if stamp.tzinfo is None:
        stamp = stamp.replace(tzinfo=timezone.utc)
    return stamp.timestamp()


def day(value: str) -> float:
    stamp = parse(value)
    if stamp is None:
        raise argparse.ArgumentTypeError(f"not a date: {value!r} (use YYYY-MM-DD)")
    return stamp


def read(path: Path, key: str | None = None) -> list:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return []
    if key and isinstance(data, dict):
        data = data.get(key, [])
    return [x for x in data if isinstance(x, dict)] if isinstance(data, list) else []


def read_log(path: Path) -> list[dict]:
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except OSError:
        return []
    entries = []
    for line in lines:
        try:
            entries.append(json.loads(line))
        except ValueError:
            continue
    return [e for e in entries if isinstance(e, dict)]


def p90(values: list[float]) -> float:
    ordered = sorted(values)
    return ordered[math.ceil(0.9 * len(ordered)) - 1] if ordered else 0.0


def waits(minutes: list[float]) -> dict:
    return {"cards": len(minutes), "median_min": round(statistics.median(minutes), 1) if minutes else 0.0,
            "p90_min": round(p90(minutes), 1), "total_h": round(sum(minutes) / 60, 1)}


def words(text: str) -> set[str]:
    """The words two asks are compared by: lower-case letters and digits, stop words dropped."""
    return {w for w in "".join(c if c.isalnum() else " " for c in text.lower()).split()
            if (len(w) > 1 or w.isdigit()) and w not in STOP_WORDS}


def shared_by_unrelated(path: str) -> bool:
    """Files two unrelated changes often both touch, so they say nothing about the same ask: docs (NORDIC_LAYOUT.md was
    in 2 of the Mason's 5 jobs on 16 Oct), tests and Godot's .uid files."""
    return path.startswith(("docs/", "tests/")) or path.endswith((".md", ".uid"))


def files_of(job: dict) -> set[str]:
    """The files a job's change touched that tell one ask from another: its outcome's and each run's proof (a run that
    didn't finish has none), less those unrelated changes share (shared_by_unrelated)."""
    outcome = job.get("outcome") if isinstance(job.get("outcome"), dict) else {}
    found = {str(f) for f in outcome.get("files") or [] if isinstance(f, str)}
    for run in job.get("runs", []):
        proof = run.get("proof") if isinstance(run, dict) and isinstance(run.get("proof"), dict) else {}
        found |= {str(f) for f in proof.get("files") or [] if isinstance(f, str)}
    return {path for path in found if not shared_by_unrelated(path)}


def reasks(goals: dict[str, dict], jobs: list[dict]) -> dict[str, dict]:
    """Which goals re-ask an earlier one (REASK_RULE): {later goal: {"of": earlier goal, "why": "same files" or
    "words 0.46", "minutes": after the earlier ended}}. Each goal is re-asked at most by the owner's next request to its
    agent, and a request re-asks at most one goal (the first to end), so a run of re-asks is a chain."""
    goal_of = {job_id: key for key, g in goals.items() for job_id in g["jobs"]}
    asked = sorted((j for j in jobs if j.get("asked_in") and j.get("id") in goal_of and parse(j.get("created_at"))),
                   key=lambda j: parse(j.get("created_at")) or 0.0)
    found: dict[str, dict] = {}
    ended = [g for g in goals.values() if g["ended"] and parse(g["finished_at"])]
    for goal in sorted(ended, key=lambda g: parse(g["finished_at"]) or 0.0):
        end = parse(goal["finished_at"]) or 0.0
        after = next((j for j in asked if j.get("agent_id") == goal["agent"] and goal_of[j["id"]] != goal["goal"]
                      and (parse(j.get("created_at")) or 0.0) >= end), None)
        if after is None or (parse(after.get("created_at")) or 0.0) - end > REASK_WINDOW:
            continue
        later = goal_of[after["id"]]
        if later in found:
            continue
        said = words(f"{after.get('title', '')} {after.get('asked_in', '')}")
        share = len(said & goal["words"]) / len(said) if said else 0.0
        if goal["files"] & goals[later]["files"]:
            why = "same files"
        elif share >= REASK_WORDS:
            why = f"words {share:.2f}"
        else:
            continue
        found[later] = {"of": goal["goal"], "why": why,
                        "minutes": round(((parse(after.get("created_at")) or end) - end) / 60)}
    return found


def goals_of(jobs: list[dict], items: dict[str, dict]) -> dict[str, dict]:
    """Each goal: its jobs in order, agent, runs, how it ended, and what reasks() compares (never in the output)."""
    goals: dict[str, dict] = {}
    for job in sorted(jobs, key=lambda j: str(j.get("created_at", ""))):
        key = str(job.get("item_id") or job.get("id"))
        # no titles in "goals": a private lane's words stay out of the ruler's output
        goal = goals.setdefault(key, {"goal": key, "agent": job.get("agent_id", ""), "jobs": [], "runs": 0,
                                      "created_at": job.get("created_at", ""), "title": str(job.get("title", "")),
                                      "private": False, "words": set(), "files": set()})
        goal["jobs"].append(job.get("id"))
        goal["runs"] += sum(1 for run in job.get("runs", []) if isinstance(run, dict) and run.get("counted", True))
        goal["state"] = job.get("state", "")  # the newest job's
        goal["finished_at"] = job.get("finished_at", "")
        goal["private"] = goal["private"] or bool(job.get("private"))
        goal["words"] |= words(f"{job.get('title', '')} {job.get('asked_in', '')}")
        goal["files"] |= files_of(job)
    for key, goal in goals.items():
        item = items.get(key)
        goal["ended"] = goal["state"] in ENDS
        goal["item_state"] = item.get("state", "") if item else ""
        # "checked": the grader verified the item; before the board there was no separate check
        goal["graded"] = goal["item_state"] == "verified"
        goal["checked"] = goal["state"] == "done" and (goal["graded"] if item else True)
        goal["first_run"] = goal["ended"] and goal["runs"] == 1 and goal["state"] == "done"
        goal["notices"] = goal["needless"] = 0
    return goals


def measure(home: Path, since: float | None = None, until: float | None = None, now: float | None = None) -> dict:
    now = datetime.now(timezone.utc).timestamp() if now is None else now

    def inside(value: object) -> bool:
        stamp = parse(value)
        return stamp is not None and (since is None or stamp >= since) and (until is None or stamp < until)

    # Every job: the newest in jobs.json, the ones it dropped in jobs_archive.jsonl (DECISIONS 235); the newest copy wins.
    jobs = list({j["id"]: j for j in read_log(home / "jobs_archive.jsonl") + read(home / "jobs.json", "jobs")
                 if j.get("id")}.values())
    approvals = read(home / "approvals.json")
    finds = read(home / "finds.json", "items")
    try:  # the phone's sent cards: only their ids and times
        texted = json.loads((home / "telegram.json").read_text(encoding="utf-8")).get("approvals") or {}
    except (OSError, ValueError, AttributeError):
        texted = {}
    items = {i["id"]: i for i in read(home / "board" / "items.json", "items") if i.get("id")}

    every = goals_of(jobs, items)
    reasked = reasks(every, jobs)  # over every goal kept: a goal near the window's edge can be re-asked past it
    again = {r["of"]: later for later, r in reasked.items()}
    goals = {k: g for k, g in every.items() if inside(g["created_at"])}
    for key, goal in goals.items():
        goal["reask_of"] = reasked.get(key, {}).get("of", "")
        goal["reasked"] = key in again
        end = parse(goal["finished_at"])
        # an ask (not itself a re-ask) done and not re-asked; one that ended under REASK_WINDOW ago can't be told yet
        goal["first_ask"] = not goal["reask_of"] and goal["state"] == "done" and not goal["reasked"]
        goal["too_recent"] = goal["first_ask"] and end is not None and now - end < REASK_WINDOW
    goal_of_job = {job_id: key for key, g in goals.items() for job_id in g["jobs"]}
    goal_of_run = {run.get("ref"): goal_of_job[job["id"]] for job in jobs if job.get("id") in goal_of_job
                   for run in job.get("runs", []) if isinstance(run, dict) and run.get("ref")}

    # Notices: each find tied to its goal through the job, the run or the watch it names. Needless: withdrawn before
    # any surface showed it (a find from before the notices PR has no withdrawn status, so none counts).
    loose = loose_needless = 0
    for find in finds:
        if not inside(find.get("created_at")):
            continue
        card = find.get("card") if isinstance(find.get("card"), dict) else {}
        ref = str(card.get("id") or "")
        key = goal_of_job.get(ref) or goal_of_run.get(ref)
        needless = find.get("status") == NEEDLESS and not any(find.get(f) for f in ("shown_at", "delivered_at", "ack"))
        if key:
            goals[key]["notices"] += 1
            goals[key]["needless"] += needless
        else:
            loose += 1
            loose_needless += needless

    for card in approvals:
        sent = texted.get(card.get("id")) if isinstance(texted, dict) else None
        if not isinstance(sent, dict) or not inside(sent.get("sent_at")):
            continue
        payload = card.get("payload") if isinstance(card.get("payload"), dict) else {}
        key = (payload.get("item_id") if payload.get("item_id") in goals else None) \
            or goal_of_job.get(payload.get("job_id")) or goal_of_run.get(payload.get("run_id"))
        if key:
            goals[key]["notices"] += 1
        else:
            loose += 1

    # Cards the owner pressed, and changes that went in
    cards = [a for a in approvals if inside(a.get("requested_at"))]
    pressed = [a for a in cards if str(a.get("decided_by", "")).startswith(OWNER) and a.get("decided_at")]

    def waited(card: dict) -> float:
        return max(0.0, ((parse(card.get("decided_at")) or now) - (parse(card.get("requested_at")) or now)) / 60)

    reasons: dict[str, dict[str, float]] = {}

    def add(agent: str, reason: str, minutes: float) -> None:
        for who in (ALL, agent):
            reasons.setdefault(who, {})
            reasons[who][reason] = reasons[who].get(reason, 0.0) + minutes

    for card in cards:
        if card.get("status") == "pending" or str(card.get("decided_by", "")).startswith(OWNER):
            label = KINDS.get(card.get("kind", ""), card.get("kind", "card"))
            add(card.get("requested_by", ""), f"your card: {label}" + (" (still waiting)" if
                                                                        card.get("status") == "pending" else ""),
                waited(card))
    for job in jobs:
        if job.get("id") in goal_of_job and float(job.get("paused_s") or 0) > 0:
            add(job.get("agent_id", ""), "job paused (limits, a run's approval)", float(job["paused_s"]) / 60)
    # A done held back for the grader: from the board's "waits for the grader" to the item's next entry
    for key in goals:
        if key not in items:
            continue
        log = read_log(home / "board" / "log" / f"{key}.jsonl")
        for n, entry in enumerate(log):
            if entry.get("kind") == "blocked" and "grader" in str(entry.get("text", "")):
                start = parse(entry.get("at"))
                after = [parse(e.get("at")) for e in log[n + 1:] if parse(e.get("at"))]
                end = after[0] if after else now
                if start:
                    add(goals[key]["agent"], "done held for the grader", (end - start) / 60)

    def block(agent: str) -> dict:
        mine = [g for g in goals.values() if agent == ALL or g["agent"] == agent]
        ran = [g for g in mine if g["ended"] and g["runs"] > 0]
        with_live = [g for g in mine if g["runs"] > 0]
        own = [a for a in pressed if agent == ALL or a.get("requested_by") == agent]
        merged = [a for a in cards if a.get("kind") in MERGES and a.get("status") == "approved"
                  and (agent == ALL or a.get("requested_by") == agent)]
        noticed = [g["notices"] for g in mine]
        asks = [g for g in ran if not g["reask_of"]]  # a re-ask joins the ask before it
        return {
            "goals_ended": len(ran),
            "asks": len(asks),
            "first_ask_done": sum(g["first_ask"] for g in asks),
            "first_ask_too_recent": sum(g["too_recent"] for g in asks),
            "re_asks": len(ran) - len(asks),
            "runs_per_goal": round(sum(g["runs"] for g in ran) / len(ran), 2) if ran else None,
            "most_runs": max((g["runs"] for g in ran), default=0),
            "runs_per_goal_with_live": round(sum(g["runs"] for g in with_live) / len(with_live), 2)
            if with_live else None,
            "first_run_done": sum(g["first_run"] for g in ran),
            "first_run_checked": sum(g["first_run"] and g["checked"] for g in ran),
            "first_run_graded": sum(g["first_run"] and g["graded"] for g in ran),
            "cards_pressed": len(own),
            "cards_not_outward": sum(a.get("kind") not in OUTWARD for a in own),
            "changes_in": len(merged),
            "card_waits": waits([waited(a) for a in own]),
            "notices_per_goal": round(sum(noticed) / len(noticed), 2) if noticed else None,
            "most_notices": max(noticed, default=0),
            "needless_notices": sum(g["needless"] for g in mine),
            "waiting_min": {k: round(v, 1) for k, v in sorted(reasons.get(agent, {}).items(), key=lambda kv: -kv[1])},
        }

    agents = sorted({g["agent"] for g in goals.values()} | {a.get("requested_by", "") for a in pressed})
    oldest = min((parse(j.get("created_at")) or now for j in jobs), default=None)
    return {
        "home": str(home),
        "since": datetime.fromtimestamp(since, timezone.utc).isoformat() if since else "",
        "until": datetime.fromtimestamp(until, timezone.utc).isoformat() if until else "",
        "kept": {"jobs": len(jobs), "archived": (home / "jobs_archive.jsonl").exists(), "oldest_job": datetime.fromtimestamp(oldest, timezone.utc).isoformat()
                 if oldest else "", "finds": len(finds), "approvals": len(approvals)},
        "overall": block(ALL),
        "agents": {a: block(a) for a in agents if a},
        "notices_not_tied_to_a_goal": loose,
        "needless_not_tied_to_a_goal": loose_needless,
        "status_that_lied": None,  # not recorded yet: work-model-v2 PR 2 (the status record) starts it
        "paused_now": [{"job": j.get("id"), "agent": j.get("agent_id"), "until": j.get("paused_until")}
                       for j in jobs if j.get("state") == "paused" and j.get("id") in goal_of_job],
        "first_ask_rule": REASK_RULE,
        # jobs carry the owner's words since DECISIONS 233: a re-ask before the first one can't be seen
        "owner_words_since": min((str(j.get("created_at", "")) for j in jobs if j.get("asked_in")), default=""),
        # each re-ask touching the window, oldest first; a private lane's goal is named by its id, never its title
        "reasked": [{"agent": every[r["of"]]["agent"], "goal": r["of"], "then": later, "why": r["why"],
                     "minutes_after": r["minutes"], "titles": [shown(every[r["of"]]), shown(every[later])]}
                    for later, r in sorted(reasked.items(), key=lambda kv: str(every[kv[0]]["created_at"]))
                    if r["of"] in goals or later in goals],
        "goals": [{k: g[k] for k in ("goal", "agent", "jobs", "runs", "state", "item_state", "ended", "first_run",
                                     "checked", "graded", "first_ask", "reasked", "reask_of", "notices", "needless",
                                     "created_at")}
                  for g in goals.values()],
    }


def shown(goal: dict) -> str:
    """A goal's title for the re-ask list; a private lane's (the Lab's, a sensitive desk's) stays out of the output."""
    return f"a private job ({goal['jobs'][0]})" if goal["private"] else goal["title"]


def text(report: dict) -> str:
    window = (f"from {report['since'][:10]}" if report["since"] else "everything kept") + \
        (f" to {report['until'][:10]}" if report["until"] else "")
    kept = report["kept"]
    lines = [f"Work ruler: {window} ({report['home']}; {kept['jobs']} jobs kept, oldest "
             f"{kept['oldest_job'][:10] or 'none'})", ""]
    head = f"{'':16}{'goals':>6}{'runs/goal':>11}{'most':>6}{'1st run':>9}{'1st ask':>9}{'cards':>7}{'changes':>9}" \
           f"{'wait med':>10}{'p90':>8}{'total':>8}{'notices':>9}{'needless':>10}"
    lines.append(head)

    def row(name: str, b: dict) -> str:
        rpg = f"{b['runs_per_goal']:.1f}" if b["runs_per_goal"] is not None else "-"
        npg = f"{b['notices_per_goal']:.1f}/{b['most_notices']}" if b["notices_per_goal"] is not None else "-"
        w = b["card_waits"]
        return (f"{name:16}{b['goals_ended']:>6}{rpg:>11}{b['most_runs']:>6}"
                f"{b['first_run_done']:>4} of{b['goals_ended']:>3}{b['first_ask_done']:>4} of{b['asks']:>3}"
                f"{b['cards_not_outward']:>7}{b['changes_in']:>9}"
                f"{w['median_min']:>7.1f} m{w['p90_min']:>6.0f} m{w['total_h']:>6.1f} h{npg:>9}"
                f"{b['needless_notices']:>10}")

    lines.append(row("all", report["overall"]))
    for agent, b in report["agents"].items():
        lines.append(row(agent, b))
    o = report["overall"]
    lines += ["",
              "goals: goals that ended and ran; 1st run: done with one run (verified by the grader: "
              f"{o['first_run_graded']}; from before the board had a grader: "
              f"{o['first_run_checked'] - o['first_run_graded']}); 1st ask: asks done that you didn't ask again "
              f"within 2 h, of asks (goals less the {o['re_asks']} re-asks; {o['first_ask_too_recent']} too recent "
              "to tell); cards: pressed by you that didn't send, spend, delete, publish or raise a permission; "
              "changes: merges that went in; wait: card waits (median, p90, total, all cards you decided); notices: "
              "walk-overs and texts, mean/most per goal; needless: notices withdrawn before anything showed them.",
              f"With goals still going: runs/goal {o['runs_per_goal_with_live']}"
              + "".join(f", {a} {b['runs_per_goal_with_live']}" for a, b in report["agents"].items()
                        if b["runs_per_goal_with_live"] is not None) + ".",
              f"Notices not tied to a goal (a task outside a job, mail, research): "
              f"{report['notices_not_tied_to_a_goal']} ({report['needless_not_tied_to_a_goal']} needless).",
              "Status that lied: not recorded yet (work-model-v2 PR 2 starts counting it).", ""]
    began = parse(report["owner_words_since"])
    early = sum(1 for g in report["goals"] if g["ended"] and g["runs"]
                and (began is None or (parse(g["created_at"]) or 0.0) < began))
    if early:
        lines += [f"{early} goals began before jobs carried your words ({report['owner_words_since'][:16] or 'none do'}"
                  "): a re-ask of those can't be seen, so 1st ask counts each as asked once.", ""]
    if report["reasked"]:
        lines.append("Asked again within 2 h (your next request to the same agent touched the same files, or shared "
                     f"{REASK_WORDS:.0%} of its words); a chain is one ask:")
        lines += [f"  Re-asked ({r['agent']}, {r['minutes_after']} min after): {r['titles'][0]} -> {r['titles'][1]} "
                  f"({r['why']})" for r in report["reasked"]]
        lines.append("")
    lines.append("Minutes waiting, by reason (one stretch can have two reasons):")
    for reason, minutes in o["waiting_min"].items():
        by = ", ".join(f"{a} {b['waiting_min'][reason]:.0f}" for a, b in report["agents"].items()
                       if reason in b["waiting_min"])
        lines.append(f"  {minutes:>8.0f}  {reason}  ({by})")
    for job in report["paused_now"]:
        lines.append(f"  paused now: {job['agent']} {job['job']} until {str(job['until'])[:16] or '?'} "
                     "(when the pause began isn't recorded, so it isn't counted above)")
    if kept["jobs"] >= JOBS_KEPT and not kept.get("archived"):
        lines += ["", f"jobs.json is full (it keeps the newest {JOBS_KEPT}): goals that began before "
                      f"{kept['oldest_job'][:16]} are missing from these numbers."]
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(description="Measure how goals went, from the records (read-only).")
    parser.add_argument("--since", type=day, help="from this day (YYYY-MM-DD, UTC)")
    parser.add_argument("--until", type=day, help="before this day (YYYY-MM-DD, UTC)")
    parser.add_argument("--home", type=Path, help="the Agora home to read (default AGORA_HOME or ~/.agent-agora)")
    parser.add_argument("--json", action="store_true", help="the numbers as JSON")
    args = parser.parse_args(argv)
    home = args.home or Path(os.environ.get("AGORA_HOME", Path.home() / ".agent-agora"))
    report = measure(home, args.since, args.until)
    print(json.dumps(report, indent=2, ensure_ascii=False) if args.json else text(report))


if __name__ == "__main__":
    main(sys.argv[1:])
