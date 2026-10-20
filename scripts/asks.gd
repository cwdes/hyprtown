extends RefCounted
## "What can I ask you?" (docs/research/hci_thesis.md move 5): what each contractor can do, in your words, drawn only from
## the grants the Agora server's charter gives it (the same record as the Can do chips and the charter stele), never from
## its persona or a model. One source for every place that answers the question: the agents' nameplates
## (scripts/nordic/agent_asks.gd), the suggestion chips beside the E prompt when you face a contractor
## (scripts/ui/asks_chips.gd), and the spoken answer to "<name>, what can you do?" (scripts/voice/voice.gd).
## A capability the charter marks as not built is left out; one this table doesn't know is said in the charter's own
## label. A grant that asks you first says so, and one at the Suggest level (charter v2, DECISIONS 140) says it only
## suggests. Nothing here grants, checks or changes anything: it only reads.
##
##   const Asks = preload("res://scripts/asks.gd")
##   Asks.can_do(sidecar, "builder")        # ["Change how your world looks and works (asks you first)", ...]
##   Asks.suggestions(sidecar, "builder")   # [["What can you do?", true], ["Build …", false]]

## Each capability as people would say it, and what to ask for it: {can, ask, sends}. `sends`: a question that only
## reads goes as it is; one that would write something (a note, a draft, a task) is put in the composer to finish.
const PLAIN := {
	"mail.brief": {"can": "Tell you what's important in your mail today", "ask": "Anything important in my mail?", "sends": true},
	"mail.read": {"can": "Sort your new mail and tell you what's in it", "ask": "What's new in my mail?", "sends": true},
	"mail.tidy": {"can": "Tidy your inbox: archive mail and leave mailing lists", "ask": "Tidy my inbox", "sends": false},
	"mail.archive": {"can": "Archive mail out of your inbox (it stays in All Mail)", "ask": "Tidy my inbox", "sends": false},
	"mail.unsubscribe": {"can": "Leave mailing lists for you", "ask": "", "sends": false},
	"mail.draft": {"can": "Draft emails into your Gmail Drafts for you to send (it never sends)", "ask": "Draft a reply to…", "sends": false},
	"contractors.create": {"can": "Draft you a new helper", "ask": "Make me a helper who…", "sends": false},
	"contractors.talk": {"can": "Ask the others a question for you", "ask": "", "sends": false},
	"contractors.ask": {"can": "Hand work to the others for you, as their own jobs", "ask": "", "sends": false},
	"agora.status": {"can": "Tell you what everyone is doing and what waits for you", "ask": "What's going on?", "sends": true},
	"world.change": {"can": "Change how your world looks and works", "ask": "Build …", "sends": false},
	"world.merge": {"can": "Put its small world changes in on its own when every check passes, with before and after pictures and Undo", "ask": "", "sends": false},
	"github.publish": {"can": "Send its finished changes to GitHub", "ask": "", "sends": false},
	"user.notify": {"can": "Message your phone when something needs you", "ask": "", "sends": false},
	"genesis.ask": {"can": "Ask Genesis when only you can settle something", "ask": "", "sends": false},
	"memory.notebook": {"can": "Remember things you tell it", "ask": "Remember that…", "sends": false},
	"web.read": {"can": "Look things up on the web for you, read-only, citing its sources", "ask": "Look … up on the web", "sends": false},
	"project.read": {"can": "Tell you where your data project stands, from its own files", "ask": "What changed?", "sends": false},
	"drops.read": {"can": "Show you the records the Mailman delivered to its drop box", "ask": "What's in your drop box?", "sends": true},
	"project.merge": {"can": "Apply its project changes on its own when every check passes, never pushed, with Undo", "ask": "", "sends": false},
	"project.change": {"can": "Work on your data project with your Claude Code", "ask": "Update the anomaly screen", "sends": true},
	"owner.watch": {"can": "Keep an eye on things and tell you when they happen", "ask": "Let me know when…", "sends": false},
	"owner.find": {"can": "Come and find you when there is news", "ask": "", "sends": false},
}
## The Lab lead (the data project's agent): PLAIN's project words are its own; a project desk's agent says "your
## project" and doesn't get the Lab's question.
const LAB := "lab"
const LAB_ASKS := ["project.change"]
## The order the plaque lists them in: what you would come for first, the background ones last.
const ORDER := ["mail.brief", "mail.read", "mail.tidy", "mail.archive", "mail.draft", "mail.unsubscribe", "project.change", "project.merge", "project.read", "drops.read", "web.read", "world.change", "world.merge",
	"owner.watch", "contractors.create", "agora.status",
	"contractors.talk", "contractors.ask", "github.publish", "user.notify", "owner.find", "genesis.ask", "memory.notebook"]
## The suggestion every contractor has: conversation needs no grant.
const WHAT := "What can you do?"
## Said to a contractor, these ask what it can do (the voice answers from its grants, scripts/voice/voice.gd).
const QUESTION := "(what (else )?(can|could|do) you( do| help( me)?( with)?)|what are you (for|able to do)|what can i ask( you)?|how can you help)"

static var _question: RegEx

## The capability ids the contractor holds that are built, in ORDER (then any others in the charter's order), with the
## grant's mode: [[id, mode]]. Empty when the charter isn't known (the server offline): unknown, not "nothing".
static func held(sidecar: Object, contractor_id: String) -> Array:
	var record: Dictionary = sidecar.charter_record(contractor_id) if sidecar else {}
	var grants: Dictionary = record.get("grants", {})
	var ids: Array = ORDER.filter(func(id): return grants.has(id))
	for id in grants:
		if not ids.has(id):
			ids.append(id)
	var out := []
	for id in ids:
		if str(sidecar.capability(id).get("status", "active")) != "active":
			continue
		out.append([id, str(grants[id])])
	return out

## Whether the charter is known for this contractor (the server has sent it).
static func known(sidecar: Object, contractor_id: String) -> bool:
	return sidecar != null and not (sidecar.charter_record(contractor_id) as Dictionary).is_empty()

## One line per thing it can do, in plain words; "(asks you first)" where the grant waits for your approval.
static func can_do(sidecar: Object, contractor_id: String) -> PackedStringArray:
	var lines := PackedStringArray()
	for pair in held(sidecar, contractor_id):
		var id: String = pair[0]
		var words: String = PLAIN.get(id, {}).get("can", str(sidecar.capability(id).get("label", id)))
		if contractor_id != LAB:
			words = words.replace("your data project", "your project")  # a project desk's agent: its own project
		lines.append(words + {"ask": " (asks you first)", "suggest": " (suggests only)"}.get(pair[1], ""))
	return lines

## What to ask it, at most `count`: "What can you do?" first, then one per grant that has a question: [[words, sends]].
static func suggestions(sidecar: Object, contractor_id: String, count := 3) -> Array:
	var out := [[WHAT, true]]
	for pair in held(sidecar, contractor_id):
		var plain: Dictionary = PLAIN.get(pair[0], {})
		if contractor_id != LAB and LAB_ASKS.has(pair[0]):
			continue  # the Lab's own questions ("Update the anomaly screen") aren't another desk's
		if str(plain.get("ask", "")) != "" and out.size() < count:
			out.append([plain["ask"], bool(plain["sends"])])
	return out

## Whether `text` asks what the contractor can do ("Builder, what can you do?", "what can I ask you?").
static func asks_what(text: String) -> bool:
	if _question == null:
		_question = RegEx.create_from_string("(?i)" + QUESTION)
	return _question.search(text) != null

## How a display name is said in a sentence: "I'm the Mason" (DECISIONS 165).
const SPOKEN := {"Mason": "the Mason"}

## Its answer to "what can you do?", from its grants alone: a short spoken paragraph.
static func answer(sidecar: Object, contractor_id: String, name: String) -> String:
	if not known(sidecar, contractor_id):
		return "I can't say just now: Hyprtown's helper program isn't running, so I don't know what I'm allowed to do."
	name = SPOKEN.get(name, name)
	var lines := can_do(sidecar, contractor_id)
	if lines.is_empty():
		return "I'm %s. I can talk with you, and nothing more: the charter gives me no other tools." % name
	var said := PackedStringArray()
	for line in lines:
		said.append(line.replace(" (asks you first)", ", once you approve").replace(" (suggests only)", ", as a suggestion for you").to_lower())
	var list := ", ".join(said.slice(0, said.size() - 1)) + (" and " if said.size() > 1 else "") + said[-1]
	return "I'm %s. I can %s. Nothing else: that's what the charter gives me." % [name, list]
