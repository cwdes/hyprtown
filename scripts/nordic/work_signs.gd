extends RefCounted
## What an agent's home says about its work, from the Agora server's records only (DECISIONS 167: a
## computer village, readable at a glance, and only when records say the work is real). One reading of the records
## per agent, shared by the job card inside each home (interiors/job_card.gd) and the signs outside it (door_signs.gd:
## the lit glass, the lantern and the slate by the door):
##   busy     work is under way now: its job's loop is running, its newest run is at work, its chat turn is using its
##            tools, its own desk reports work (the Mailman's check, Genesis' round), or the
##            board has it on a live item or supervising live ones (sidecar board.py `work`, from item states only)
##   waiting  something needs the owner: its job waits for an OK (proposed, or a step's approval), an approval it asked
##            for is pending, or its run waits for the owner's answer
##   state    the card's word: "waiting", "working", "paused" (its job held by a limit until a time), "queued" (its job
##            waits on its own other work), "blocked" (its board item is), or how its
##            last job (or a newer run) ended: "done", "failed" (failed, stuck, out of limits, interrupted),
##            "stopped"; "" for nothing to say
##   line     the job's own line (jobs.py `line`), else the run's step, the chat call, the desk's line
##   title    the job's title (the run's when there is no job)
## Offline nothing is busy or waiting (never claim work the server can't vouch for). The Lab's jobs are private
## (jobs.py PRIVATE): `public_line` and `public_title` say only "a job on the data project" and its state.
const LIVE := ["proposed", "running", "waiting", "paused"]
const FAILED := ["failed", "stuck", "out_of_limits"]
const WORK_STATES := ["working", "delegating", "overseeing", "reviewing"]
const PRIVATE := ["lab"]
## Each agent's home (Layout.BUILDINGS keys).
const HOMES := {"lab": "lab", "builder": "builders_hall", "correspondent": "correspondent_post",
	"genesis": "genesis_cliff_house"}
const STATE_WORDS := {"proposed": "Waiting for your OK", "running": "Working", "waiting": "Waiting for you", "paused": "Paused"}
## A board item's line (sidecar board.py `work`), under its title.
const BOARD_WORDS := {"working": "Working on it", "supervising": "Supervising", "blocked": "Blocked"}

## The agent's newest job as last reported ({} for none). The server lists them newest first.
static func job_of(sidecar: Node, agent_id: String) -> Dictionary:
	var jobs = sidecar.get("jobs") if sidecar != null else null
	if not jobs is Dictionary:
		return {}
	var newest := {}
	for item in jobs.get("items", []):
		if item is Dictionary and str(item.get("agent_id", "")) == agent_id:
			if newest.is_empty() or str(item.get("created_at", "")) > str(newest.get("created_at", "")):
				newest = item
	return newest

## A pending approval the agent asked for ({} for none).
static func approval_of(sidecar: Node, agent_id: String) -> Dictionary:
	var approvals = sidecar.get("approvals") if sidecar != null else null
	if not approvals is Dictionary:
		return {}
	for item in approvals.get("items", []):
		if item is Dictionary and str(item.get("status", "")) == "pending" and str(item.get("requested_by", "")) == agent_id:
			return item
	return {}

## The agent's own desk reports work (beyond jobs, runs and chat turns): its line, or "" for none.
static func desk_work(sidecar: Node, agent_id: String) -> String:
	match agent_id:
		"correspondent":
			var mail = sidecar.get("mail")
			var status = mail.get("status", {}) if mail is Dictionary else {}
			if status is Dictionary and str(status.get("state", "")) == "checking":
				return {"reading": "Reading the mail", "sorting": "Sorting the mail", "foia": "Recording public records",
					"saving": "Saving a delivery"}.get(str(status.get("step", "")), "Checking the mail")
		"genesis":
			var rounds = sidecar.get("rounds")
			if rounds is Dictionary and bool(rounds.get("running", false)):
				return "On a round of Hyprtown"
	return ""

## The reading (see the header). Offline: {} values, nothing busy or waiting.
static func status(sidecar: Node, agent_id: String) -> Dictionary:
	var out := {"busy": false, "waiting": false, "state": "", "line": "", "title": "", "private": PRIVATE.has(agent_id),
		"job": ""}
	if sidecar == null or not sidecar.is_ready():
		return out
	var job := job_of(sidecar, agent_id)
	var job_state := str(job.get("state", ""))
	# The server's one reading of its job while it is live (sidecar jobs.py `status_of`, DECISIONS 231): "needs_you"
	# only when something waits on the owner, "queued" for its own waits, "paused" on a limit until a time.
	var said: Dictionary = job.get("status", {}) if job.get("status") is Dictionary else {}
	var told := str(said.get("state", "")) if LIVE.has(job_state) else ""
	var run: Dictionary = sidecar.latest_run(agent_id) if sidecar.has_method("latest_run") else {}
	var running := str(run.get("status", "")) == "running"
	var chat: Dictionary = sidecar.chat_work(agent_id) if sidecar.has_method("chat_work") else {}
	var desk := desk_work(sidecar, agent_id)
	var approval := approval_of(sidecar, agent_id)
	var item: Dictionary = sidecar.board_work(agent_id) if sidecar.has_method("board_work") else {}
	var item_state := str(item.get("state", ""))
	out["job"] = str(job.get("id", ""))
	var job_busy := told in ["working", "checking"] if told != "" else job_state == "running"
	var job_waiting := told == "needs_you" if told != "" else job_state in ["proposed", "waiting"]
	out["busy"] = job_busy or (running and str(run.get("lead_state", "")) in WORK_STATES) \
		or not chat.is_empty() or desk != "" or (item_state in ["working", "supervising"] and told in ["", "working", "checking"])
	out["waiting"] = job_waiting or not approval.is_empty() \
		or (running and str(run.get("lead_state", "")) == "needs_you")
	# The line: the job's own words while it is live, else what is under way, else what waits.
	var line := ""
	if job_state in LIVE:
		line = str(said.get("why", "")) if told != "" and told != "working" else str(job.get("line", ""))
		if line == "":
			line = STATE_WORDS.get(job_state, "")
		out["title"] = str(job.get("title", ""))
	if line == "" and running:
		line = str(run.get("lead_detail", ""))
		if line == "":
			line = str(run.get("title", ""))
	if line == "" and not chat.is_empty():
		line = str(chat.get("label", "")) if str(chat.get("state", "")) == "tool" else "Reading what came back"
	if line == "" and desk != "":
		line = desk
	if line == "" and not item.is_empty():
		line = BOARD_WORDS.get(item_state, "")
		if out["title"] == "":
			out["title"] = str(item.get("title", ""))
	if line == "" and not approval.is_empty():
		line = "Waiting for your OK"
	if out["title"] == "" and running:
		out["title"] = str(run.get("title", ""))
	# The card's word.
	if out["waiting"]:
		out["state"] = "waiting"
	elif out["busy"]:
		out["state"] = "working"
	elif job_state == "paused" or told == "paused":
		# Held by a limit until a time the job's line names (jobs.py): not at work, nothing waiting on the owner.
		out["state"] = "paused"
	elif told == "queued":
		# Its own wait (its other runs first): not at work, nothing waiting on the owner.
		out["state"] = "queued"
	elif item_state == "blocked":
		out["state"] = "blocked"
	else:
		out["state"] = ended(job, run)
		if out["state"] != "":
			var newer_run := ended_run_is_newer(job, run)
			out["title"] = str((run if newer_run else job).get("title", ""))
			line = str(run.get("detail", "")) if newer_run else str(job.get("line", ""))
	out["line"] = line.strip_edges()
	return out

## How the newest of its last job and its last run ended: "done", "failed", "stopped", or "" (nothing, or still going).
static func ended(job: Dictionary, run: Dictionary) -> String:
	if ended_run_is_newer(job, run):
		match str(run.get("status", "")):
			"completed":
				return "done"
			"failed", "interrupted":
				return "failed"
			_:
				return ""
	var state := str(job.get("state", ""))
	if state == "done":
		return "done"
	if state in FAILED:
		return "failed"
	if state == "stopped":
		return "stopped"
	return ""

## A finished run newer than the job's end (a run of its own, outside any job): its ending is the newer news.
static func ended_run_is_newer(job: Dictionary, run: Dictionary) -> bool:
	var finished := str(run.get("finished_at", "")) if run.get("finished_at") != null else ""
	if finished == "" or str(run.get("status", "")) == "running":
		return false
	if job.is_empty():
		return true
	var job_end := str(job.get("finished_at", "")) if job.get("finished_at") != null else ""
	return finished > job_end and not LIVE.has(str(job.get("state", "")))

## What the outside slate may say (the Lab's work stays inside: "a job on the data project").
static func public_line(reading: Dictionary) -> String:
	if bool(reading.get("private", false)):
		return {"waiting": "Waiting for you", "working": "At work", "done": "Finished", "failed": "Stuck"}.get(str(reading.get("state", "")), "")
	return str(reading.get("line", ""))

static func public_title(reading: Dictionary) -> String:
	if bool(reading.get("private", false)):
		return "A job on the data project" if str(reading.get("job", "")) != "" else ""
	return str(reading.get("title", ""))
