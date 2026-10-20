extends RefCounted
## GitHub in the interface: where your branch stands against GitHub, with Check GitHub and Publish, in About under the
## Agora server's own part; and the Approvals card for the requests to publish or to merge GitHub's work in. Everything
## shown is the server's `repo` snapshot (sidecar/agora_sidecar/publish.py) or an approval's own record: nothing here
## says something was published before git on the server has done it.
##   About > … Connection > GitHub [RepoStatus, RepoNotice?, RepoOwn?, RepoCommits?, RepoIncoming?, RepoBehind?,
##                                  RepoWarning?, RepoLast?, RepoActions [PublishRepo?, MergeRepo?, RefreshRepo, OpenSync?]]
## Where the Mason's settled merges publish on their own (the repository is private, DECISIONS 272), RepoOwn says so, and
## when GitHub is ahead, RepoBehind says nothing publishes until you pull.
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
## About asks the server to check GitHub again when it last did longer ago than this.
const STALE_SECONDS := 600
const BUSY := {"fetching": "Reading GitHub…", "pushing": "Pushing to GitHub…", "syncing": "Merging GitHub's changes…"}
const LAST_STATE := {"running": "under way", "done": "done", "failed": "failed", "interrupted": "interrupted"}
## The toast for each request the card sends: what the server will do with it, not that it is done.
const SENT := {"refresh": "Sent. The Hyprtown server checks GitHub.",
	"publish": "Sent. The Hyprtown server pushes exactly the commit shown, if GitHub still matches.",
	"sync": "Sent. The Hyprtown server merges exactly GitHub's commit shown, if nothing moved."}

var ui: CanvasLayer
## About's GitHub column, rebuilt in place while About is open.
var column: VBoxContainer
## Why the server refused this world's last click, from the message that answered it (the client never keeps it):
## shown until the next repo message or until About opens again.
var notice := ""

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	ui.sidecar.repo_changed.connect(func(repo: Dictionary):
		notice = str(repo.get("notice", ""))
		refresh())

# ---- About ---------------------------------------------------------------------------------------------------------

func build(parent: Node) -> void:
	column = Kit.column(parent, 6)
	column.name = "GitHub"
	notice = ""
	fill()
	var repo: Dictionary = ui.sidecar.repo
	if ui.sidecar.is_ready() and not repo.is_empty() and str(repo.get("busy", "")) == "" and checked_long_ago(repo):
		ui.sidecar.repo_action("refresh")

func refresh() -> void:
	if ui.current_view == "about" and is_instance_valid(column):
		fill()

## True when the server hasn't read GitHub yet, or did so more than STALE_SECONDS ago.
static func checked_long_ago(repo: Dictionary) -> bool:
	var at := str(repo.get("fetched_at", "") if repo.get("fetched_at") != null else "")
	if at == "":
		return true
	var seconds := Time.get_unix_time_from_datetime_string(at.left(19))
	return Time.get_unix_time_from_system() - seconds > STALE_SECONDS

func fill() -> void:
	for child in column.get_children():
		column.remove_child(child)
		child.queue_free()
	var repo: Dictionary = ui.sidecar.repo
	if not ui.sidecar.is_ready() or repo.is_empty():
		column.visible = false  # offline, or a server from before publishing: nothing to say about GitHub
		return
	column.visible = true
	var gap := Control.new()  # a part of its own, set apart from the server's buttons above
	gap.custom_minimum_size = Vector2(0, 8)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(gap)
	Kit.label(column, "GitHub", "Subhead")
	var state := str(repo.get("state", "unknown"))
	var busy := str(repo.get("busy", ""))
	var ahead := int(repo.get("ahead", 0))
	var behind := int(repo.get("behind", 0))
	if busy != "":
		Kit.status_line(column, BUSY.get(busy, "Working on GitHub…"), Tokens.INFO).name = "RepoStatus"
	else:
		Kit.status_line(column, status_words(repo), status_color(repo)).name = "RepoStatus"
	if notice != "":
		Kit.paragraph(column, notice, "Callout", Tokens.chip_text(Tokens.FAILED)).name = "RepoNotice"
	if str(repo.get("fetch_error", "")) != "":
		Kit.paragraph(column, str(repo["fetch_error"]), "Caption", Tokens.chip_text(Tokens.FAILED)).name = "RepoFetchError"
	if repo.get("sample", false):
		Kit.paragraph(column, "Offline test: a made-up GitHub; nothing leaves this computer.", "Caption").name = "RepoSample"
	if state == "ready" and (repo.get("on_its_own", false) or str(repo.get("own_detail", "")) != ""):
		Kit.paragraph(column, own_words(repo), "Caption").name = "RepoOwn"
	var commits: Array = repo.get("commits", [])
	if state == "ready" and ahead > 0 and not commits.is_empty():
		var list := Kit.column(column, 2)
		list.name = "RepoCommits"
		if behind > 0:  # both moved: say whose these are, apart from GitHub's below
			Kit.label(list, "Your commits GitHub doesn't have", "Caption", Tokens.SECONDARY)
		for entry in commits:
			Kit.paragraph(list, "%s  %s" % [entry.get("sha", ""), entry.get("subject", "")], "Caption", Tokens.PRIMARY)
		if ahead > commits.size():
			Kit.paragraph(list, "… and %d more" % (ahead - commits.size()), "Caption")
	var sync := pending_request("repo.sync")
	var branch := str(repo.get("branch", "main"))
	if state == "ready" and behind > 0:
		var incoming: Array = repo.get("incoming", [])
		if not incoming.is_empty():
			var theirs := Kit.column(column, 2)
			theirs.name = "RepoIncoming"
			Kit.label(theirs, "GitHub's commits your %s doesn't have" % branch, "Caption", Tokens.SECONDARY)
			for entry in incoming:
				Kit.paragraph(theirs, "%s  %s" % [entry.get("sha", ""), entry.get("subject", "")], "Caption", Tokens.PRIMARY)
			if behind > incoming.size():
				Kit.paragraph(theirs, "… and %d more" % (behind - incoming.size()), "Caption")
		Kit.paragraph(column, behind_words(repo), "Callout").name = "RepoBehind"
		if str(repo.get("warning", "")) != "":
			warning_block(column, str(repo["warning"]), repo.get("touches", [])).name = "RepoWarning"
	var last = repo.get("last")
	if last is Dictionary and not last.is_empty():
		Kit.paragraph(column, last_words(last), "Caption").name = "RepoLast"
	var actions := Kit.row(column, 8)
	actions.name = "RepoActions"
	if state == "ready" and ahead > 0 and behind == 0 and busy == "":
		var publish := Kit.button(actions, "Publish %d commit%s" % [ahead, "" if ahead == 1 else "s"],
			publish_shown.bind(str(repo.get("sha", "")), str(repo.get("remote_sha", ""))), "Primary")
		publish.name = "PublishRepo"
		publish.tooltip_text = "Pushes exactly commit %s to %s on GitHub, only if GitHub still has what this card shows. Fast-forward only; nothing is ever forced." % [
			str(repo.get("sha", "")).left(8), repo.get("branch", "main")]
	if state == "ready" and behind > 0 and busy == "":
		var merge := Kit.button(actions, "Merge GitHub's changes",
			sync_shown.bind(str(repo.get("sha", "")), str(repo.get("remote_sha", ""))), "Primary")
		merge.name = "MergeRepo"
		merge.tooltip_text = "Merges exactly GitHub's commit %s into your %s at %s, only if neither moved. A merge (or a fast-forward), never a rebase; nothing is pushed." % [
			str(repo.get("remote_sha", "")).left(8), branch, str(repo.get("sha", "")).left(8)]
	# Beside a primary action it is a full capsule of the same height; alone, a small one.
	var check := Kit.button(actions, "Check GitHub", func(): send("refresh"), "Capsule" if actions.get_child_count() > 0 else "Small")
	check.name = "RefreshRepo"
	check.disabled = busy != ""
	check.tooltip_text = "Fetches from GitHub with your own git login, then says what each side has. Changes nothing."
	if not sync.is_empty():
		Kit.button(actions, "See the merge request", ui.show_approvals.bind(true, str(sync["id"])), "Small").name = "OpenSync"

## Whether the Mason's settled merges go to GitHub on their own (sidecar publish.py, DECISIONS 272), in the server's
## words when they don't.
static func own_words(repo: Dictionary) -> String:
	if repo.get("on_its_own", false):
		return "Publishes on its own: once the Mason's merges settle, the Hyprtown server pushes them to GitHub (your repository is private) and tells you. Your own Publish below still works."
	return str(repo.get("own_detail", ""))

## What merging GitHub's changes does, for the commits the card shows. Where the Mason's merges publish on their own,
## first that nothing publishes until GitHub's commits are in your branch.
static func behind_words(repo: Dictionary) -> String:
	var behind := int(repo.get("behind", 0))
	var ahead := int(repo.get("ahead", 0))
	var branch := str(repo.get("branch", "main"))
	var words := "GitHub has %d commit%s your %s doesn't" % [behind, "" if behind == 1 else "s", branch]
	if ahead > 0:
		words += ", and your %s has %d of its own" % [branch, ahead]
	if repo.get("on_its_own", false):
		words += ". Nothing is published until they're in your %s: pull them in a terminal (git pull --no-rebase --no-edit), or merge them here, and the Mason's merges publish on their own after that" % branch
	words += ". Merging brings in exactly GitHub's commit %s by a merge commit (or a fast-forward), never a rebase; if they don't merge cleanly, nothing changes. It pushes nothing" % str(repo.get("remote_sha", "")).left(8)
	if ahead > 0 and not repo.get("on_its_own", false):
		words += "; afterwards you're asked to publish your %s" % branch
	return words + ". It needs %s checked out with no uncommitted changes. Or merge them yourself in a terminal: git merge %s/%s." % [
		branch, repo.get("remote", "origin"), repo.get("remote_branch", branch)]

## A merge of GitHub's work that changes the charter or the Agora server, said plainly with the files it touches.
static func warning_block(parent: Node, warning: String, touches) -> Control:
	var block := Kit.column(parent, 2)
	Kit.paragraph(block, warning, "Callout", Tokens.chip_text(Tokens.NEEDS_YOU))
	if touches is Array and not touches.is_empty():
		Kit.paragraph(block, ", ".join(PackedStringArray(touches)), "Caption")
	return block

func status_words(repo: Dictionary) -> String:
	var state := str(repo.get("state", "unknown"))
	var detail := str(repo.get("detail", ""))
	match state:
		"unknown":
			return detail if detail != "" else "Not checked yet."
		"ready":
			var at := str(repo.get("fetched_at", "") if repo.get("fetched_at") != null else "")
			return detail + (" · as of %s" % Records.format_time(at) if at != "" else " · not fetched yet")
	return detail

func status_color(repo: Dictionary) -> Color:
	match str(repo.get("state", "")):
		"ready":
			if str(repo.get("fetch_error", "")) != "":
				return Tokens.FAILED
			if int(repo.get("behind", 0)) > 0:
				return Tokens.NEEDS_YOU
			return Tokens.SUCCESS if int(repo.get("ahead", 0)) == 0 else Tokens.INFO
		"unknown":
			return Tokens.OFFLINE
	return Tokens.OFFLINE

## The last push or merge, worded honestly: an interrupted one may or may not have reached GitHub.
static func last_words(last: Dictionary) -> String:
	var what := "Publish of %s" % last.get("sha", "") if last.get("action", "") == "publish" else "Merge of GitHub's %s" % last.get("sha", "")
	var by := " from your phone" if last.get("by", "") == "you (phone)" else (" on its own" if last.get("by", "") == "Hyprtown" else "")
	var words := "Last: %s%s, %s" % [what, by, LAST_STATE.get(str(last.get("state", "")), str(last.get("state", "")))]
	if str(last.get("detail", "")) != "":
		words += ": " + str(last["detail"])
	return words

func publish_shown(sha: String, remote_sha: String) -> void:
	send("publish", {"sha": sha, "remote_sha": remote_sha})

func sync_shown(sha: String, remote_sha: String) -> void:
	send("sync", {"sha": sha, "remote_sha": remote_sha})

func send(action: String, extra: Dictionary = {}) -> void:
	if ui.sidecar.repo_action(action, extra):
		ui.toast(SENT.get(action, "Sent."))
	else:
		ui.toast("Not sent: the Hyprtown server is offline")

func pending_request(kind: String) -> Dictionary:
	for item in ui.sidecar.approvals.get("items", []):
		if item.get("kind", "") == kind and item.get("status", "") == "pending":
			return item
	return {}

# ---- Approvals ------------------------------------------------------------------------------------------------------

## A request to publish, or to merge GitHub's work in. Plain words first (usability fix 3): what goes where, the
## changes by their own subjects, and what deciding does; the exact tips, branch and commits under Details. A made-up
## GitHub (the offline test) and a merge that would change the charter say so in plain view.
func repo_card(card: VBoxContainer, item: Dictionary, who: String, page) -> void:
	var payload: Dictionary = item.get("payload", {})
	var publishing: bool = item["kind"] == "repo.publish"
	var branch := str(payload.get("branch", "main"))
	var sha := str(payload.get("sha", "")).left(8)
	var remote_sha := str(payload.get("remote_sha", "")).left(8)
	var commits: Array = payload.get("commits", [])
	page.top_line(card, item, ("%s's change can go to GitHub, your online copy" % who) if publishing
		else "Your online copy on GitHub has newer changes")
	page.title(card, ("Send %s to GitHub" % changes_words(commits.size(), "this change")) if publishing
		else "Bring in %s from GitHub" % changes_words(commits.size(), "GitHub's changes"))
	page.waiting_reason(card, item)
	if payload.get("sample", false):
		Kit.chip(Kit.flow(card), "Made-up GitHub (offline test)", Tokens.OFFLINE, "Nothing leaves this computer.")
	if not commits.is_empty():
		Kit.label(card, "What goes to GitHub" if publishing else "What comes from GitHub", "Caption", Tokens.SECONDARY)
		var plain := Kit.card(card, "Surface")
		plain.get_parent().name = "Changes"
		for entry in commits:
			Kit.paragraph(plain, str(entry.get("subject", "")), "Body", Tokens.PRIMARY)
	if not publishing and str(payload.get("warning", "")) != "":
		var authority := warning_block(card, str(payload["warning"]), payload.get("touches", []))
		authority.name = "Authority"
		Kit.paragraph(authority, "Merging gives the running server these rules and code, so it is decided here, not from the phone: read them on GitHub first.", "Caption").name = "DecidedHere"
	if publishing:
		page.explanation(card, "Sending copies exactly this version to your online copy on GitHub, with your own GitHub login, and only if GitHub hasn't changed since; nothing there is ever overwritten. Rejecting changes nothing.")
	else:
		page.explanation(card, "Bringing them in adds GitHub's changes to your copy on this computer and keeps yours. If the two don't fit together, nothing changes. Nothing is sent. Rejecting changes nothing.")
	var exact: VBoxContainer = page.details(card)
	Kit.paragraph(exact, item.get("summary", ""), "Callout", Tokens.PRIMARY).name = "Summary"
	var facts := Kit.flow(exact)
	facts.name = "Facts"
	if publishing:
		Kit.chip(facts, "Fast-forward only", Tokens.SUCCESS, "GitHub takes the push only if it adds to what it has. Nothing is ever forced.")
		Kit.chip(facts, "commit %s → %s" % [sha, branch], Tokens.INK, "Publishing pushes exactly this commit.")
	else:
		Kit.chip(facts, "A merge, never a rebase", Tokens.SUCCESS, "Your commits stay as they are; a merge commit joins the two when both moved.")
		Kit.chip(facts, "%s file%s" % [int(payload.get("files", 0)), "" if int(payload.get("files", 0)) == 1 else "s"], Tokens.INK,
			"Files GitHub's commits change.")
	if remote_sha != "":
		Kit.chip(facts, "GitHub at %s" % remote_sha, Tokens.INK, "What GitHub had when this was asked; deciding checks it again.")
	if str(payload.get("repo_name", "")) != "":
		Kit.chip(facts, str(payload["repo_name"]), Tokens.INK)
	if not commits.is_empty():
		Kit.label(exact, "Your commits GitHub doesn't have" if publishing else "GitHub's commits your %s doesn't have" % branch, "Caption", Tokens.SECONDARY)
		var list := Kit.card(exact, "Surface")
		list.get_parent().name = "Commits"
		for entry in commits:
			Kit.paragraph(list, "%s  %s" % [entry.get("sha", ""), entry.get("subject", "")], "Body", Tokens.PRIMARY)
	if publishing:
		Kit.paragraph(exact, "Publishing pushes exactly commit %s to %s on GitHub, with your own git login, only if GitHub still has %s there; then it reports how it went. Nothing is ever forced. Rejecting changes nothing." % [
			sha, branch, remote_sha if remote_sha != "" else "nothing"], "Caption").name = "ExactExplanation"
		page.decision_row(card, item, "Send to GitHub")
	else:
		Kit.paragraph(exact, "Merging brings exactly GitHub's commit %s into your %s at %s, by a merge commit (or a fast-forward when yours has nothing new), never a rebase. If they don't merge cleanly, nothing changes. It pushes nothing. Rejecting changes nothing." % [
			remote_sha, branch, sha], "Caption").name = "ExactExplanation"
		page.decision_row(card, item, "Bring in GitHub's changes")

## "this change" for one, "these 3 changes" for more.
static func changes_words(count: int, one: String) -> String:
	return one if count <= 1 else "these %d changes" % count
