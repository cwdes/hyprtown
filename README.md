<div align="center">

# Hyprtown

**An interaction medium for many AI agents at once.**<br>
Set what each agent may do, hand out jobs, and watch the agents work and pass work to each other, all in one shared, visible place instead of a stack of chat windows.

[![Python](https://img.shields.io/badge/Python-3.12+-3776ab?logo=python&logoColor=white)](sidecar/pyproject.toml)
[![Rust](https://img.shields.io/badge/Rust-GDExtension_+_CEF-b7410e?logo=rust&logoColor=white)](browser/)
[![Godot 4.7](https://img.shields.io/badge/Godot-4.7-478cbf?logo=godotengine&logoColor=white)](https://godotengine.org)
[![Blender](https://img.shields.io/badge/Blender-every_model_scripted-e87d0d?logo=blender&logoColor=white)](tools/blender/)
[![Linux](https://img.shields.io/badge/Linux-Hyprland-1793d1?logo=linux&logoColor=white)](#platforms)
[![MIT licence](https://img.shields.io/badge/licence-MIT-2ea44f)](LICENSE)

</div>

![The lodge at dusk, seen from the boardwalk across the water, with the falls and Genesis's cliff house on the ledge above](.github/media/hero.jpg)

<p align="center"><sub>Home, the lodge, at dusk, with the falls behind it and Genesis's cliff house lit on the ledge above. Every picture and clip on this page was rendered by Hyprtown's own tools.</sub></p>

Hyprtown is an interface for working with *n* active AI agents on your own computer. Each agent is a lasting record (its job, its permissions, its models and a notebook it keeps) with a body and a home in a small shared world. You ask one in plain words; it proposes a job; you approve it once; and when the work is done or it needs you, it walks over to tell you. A local server (`sidecar/`) holds every record, runs the agents and enforces what each of them may do. The world draws only what the server reports, so what you see is the real state: an agent at its desk is a job running.

> [!NOTE]
> **Status: a finished experiment.** It is published as it was left. It isn't maintained, and pull requests aren't being accepted. Fork it freely under the [MIT licence](LICENSE).
>
> An independent project, not made by, affiliated with or endorsed by Anthropic. Claude and Claude Code are trademarks of Anthropic.

## The thesis

A chat window is a good interface for one agent. It stops working at *n*. Once several agents are active, the questions that matter are about the whole system, not any one conversation: who may do what, who is working on what, who is handing what to whom, and what is waiting on you. A stack of chat threads answers none of them at a glance.

Hyprtown's bet is that the answer is a **place**. Give every agent a home and a body, and make the system's state the scenery. People already know how to read a space: who's busy, who's walking where, what's piling up at the door, all without opening anything.

| What you need to know | In a stack of chats | In Hyprtown |
| --- | --- | --- |
| **Who may do what** | Buried in prompts | A charter only you edit, set per agent and per capability on one page and enforced by the server. It also stands in the world as architecture: the Mailman's jetty and boat exist while it holds mail permissions, Genesis's radio mast while it may text your phone, an amber lamp at the door of any agent that must ask first, and a half-built islet while a new agent's draft waits for you. |
| **Who is working on what** | Scroll back through each thread | Agents at their desks, nameplates reading "at work", the Mason's banner naming its job, and the counts written over the fjord. |
| **Who is handing what to whom** | Invisible | Handoffs between agents follow routes declared in [`data/agent-comms-org.json`](data/agent-comms-org.json). Each is walked across the world, carrying only the fields its route declares; questions and requests go along the reporting lines. |
| **What needs you** | One notification among many | The agent walks over and tells you, or Genesis texts your phone while you're away. Cards wait at Home, and the Work panel (J) lists what needs you, what's under way and what came back. |
| **What changed** | A diff in a log | A report with before-and-after pictures, and Undo. |

The 3D world is the medium, not the point. Godot happens to render it, but the records, permissions, jobs and routes all live in the server; the world only shows them.

## Highlights

- **Permissions you can set and see.** A capability charter, four trust levels, risk classes that always ask, a per-turn guard against prompt injection, and approvals for anything that hands over authority confirmed *outside* the 3D client. See [How access works](#how-access-works).
- **Jobs, not chats.** Every request becomes one job (a goal, a short plan and its limits) that you approve once, or let run where you've allowed it. A judge checks the result against what you asked before it comes back to you.
- **Agent-to-agent handoffs on declared routes.** Who may carry what to whom is written down; a route opens a walk, carries only its declared fields and grants nothing.
- **Real work, sandboxed.** Code changes happen in a private copy, run by your own Claude Code under bubblewrap, and what goes in by itself comes with Undo.
- **A world built from code.** Every model, atlas and texture in `assets/nordic/` is generated by Python scripts in Blender (`tools/blender/`). The islands, ways and interiors are laid out in GDScript (`scripts/nordic/layout.gd`) and baked.
- **Full stack.** A Python asyncio WebSocket server (88 modules) that holds every record and enforces every permission; a Godot 4.7 client that draws it (about 99k lines of GDScript and 38 shaders); a Rust GDExtension that embeds Chromium for the in-world screens; local push-to-talk voice (faster-whisper and Kokoro).
- **Tested.** 892 server unit tests (886 pass and 6 skip on Python 3.12) and 54 headless world test scripts.

## A look around

<table>
<tr>
<td width="50%" valign="top"><img src=".github/media/genesis-panel.webp" alt="Genesis's chat window growing out of its body: Ask Genesis anything, with suggestions and the agent bar below"><br><sub><b>Talk to an agent.</b> Its window grows out of its body. This one runs against the offline test model, so the replies are canned.</sub></td>
<td width="50%" valign="top"><img src=".github/media/mason-at-work.webp" alt="The Mason striding back through its hall to its desk as a job starts"><br><sub><b>Work you can watch.</b> A sample job starts and the Mason strides back to its desk; its nameplate turns to "at work".</sub><br><br><img src=".github/media/mailman-errand.webp" alt="The camera following the Mailman out of the Post and along the lantern-lit boardwalk"><br><sub><b>Agents hand work to each other.</b> The Mailman carries a sample records delivery from the Post to the Analyst's lab.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src=".github/media/walk-in.webp" alt="Walking up the boardwalk toward the lodge at dusk, the falls behind"><br><sub><b>Wind, water, mist.</b> Walking up the boardwalk toward the lodge.</sub></td>
<td width="50%" valign="top"><img src=".github/media/town-aerial.jpg" alt="The town from above: pavilions on islands joined by boardwalks, the fjord cliff and falls behind"><br><sub><b>The town from above.</b> Pavilions on islands joined by boardwalks, with the cliff house on its ledge by the falls.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src=".github/media/sky-display.jpg" alt="The Post at dusk with the sky display over the fjord: 11 to read, 0 at work, 0 waiting for you"><br><sub><b>The sky display.</b> Mail, work under way and what waits for you, written over the fjord (sample numbers).</sub></td>
<td width="50%" valign="top"><img src=".github/media/masons-hall.jpg" alt="The Mason standing in its long glass hall under the cliff"><br><sub><b>The Well.</b> The Mason's hall. Its banner says what it is working on.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src=".github/media/masons-map.jpg" alt="A miniature of the whole town on a table inside the Mason's hall"><br><sub><b>The Mason's map.</b> A miniature of the whole world, inside the hall of the agent that changes it.</sub></td>
<td width="50%" valign="top"><img src=".github/media/council-hall.jpg" alt="A round table under a ring chandelier in a colonnaded hall"><br><sub><b>The Council Hall.</b> Advisory lenses deliberate here in turns, with sources and dissents. They never act.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src=".github/media/mailman-sorting.jpg" alt="The Mailman at the post table sorting a sample mailbox: 3 important, 8 can wait, 41 promotions"><br><sub><b>The Post.</b> The Mailman sorts the offline sample mailbox.</sub></td>
<td width="50%" valign="top"><img src=".github/media/lodge-deck.jpg" alt="The lodge's lit glass corner on its deck, with the Mason's hall across the water"><br><sub><b>Home.</b> The lodge's deck, where whatever needs you lands.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src=".github/media/the-post.jpg" alt="The jetty's end at dusk, the Post lit on the right and the lodge across the water"><br><sub><b>The jetty.</b> The Post on its skerry, the lodge beyond.</sub></td>
<td width="50%" valign="top"><img src=".github/media/cast.jpg" alt="Four characters on the lodge's deck: Genesis, the Mason, the Mailman and a townsperson"><br><sub><b>The cast.</b> Genesis, the Mason, the Mailman and a townsperson.</sub></td>
</tr>
</table>

<sub>Rendered by Hyprtown's own tools (`tools/shot.gd --world --group=vista`, `tools/review_motion.sh`). The clips ran against a throwaway `--fake` server, so every number and job in them is labelled sample data. The MP4s, with sound, are in [`.github/media/`](.github/media/).</sub>

## How access works

Every agent's authority is written down in one file, [`data/charter.json`](data/charter.json), that only you edit. The server gives an agent a tool only if the charter grants it the capability behind it, so a model never even sees a tool it doesn't hold. Enforcement lives in [`sidecar/agora_sidecar/charter.py`](sidecar/agora_sidecar/charter.py), not in a prompt.

### The chain of command

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 320, "nodeSpacing": 24, "rankSpacing": 46}}}%%
flowchart TD
    you(["<b>You</b><br/>edit the charter · set every level"])
    genesis["<b>Genesis</b> · chief of staff<br/>reads the web · texts your phone<br/>hands out work · sees who's busy"]
    mason["<b>The Mason</b><br/>this world's code,<br/>in a sandboxed copy"]
    mailman["<b>The Mailman</b><br/>reads, sorts and<br/>drafts your Gmail"]
    analyst["<b>The Analyst</b><br/>one private<br/>data project"]
    desks["<b>Project desks</b><br/>one coding agent<br/>per repository"]
    council["<b>The council</b><br/>advises only"]
    helpers["<b>New helpers</b><br/>exist once you approve<br/>notebook only"]

    you ==> genesis
    genesis --> mason
    genesis --> mailman
    genesis --> analyst
    genesis --> desks
    genesis -. convenes .-> council
    genesis -. drafts .-> helpers

    classDef owner fill:#f5c542,stroke:#8a6d00,color:#1a1a1a,stroke-width:2px
    classDef chief fill:#24292f,stroke:#f5c542,color:#ffffff,stroke-width:2px
    classDef agent fill:#dde7f0,stroke:#4f6f8f,color:#1a1a1a
    classDef advisory fill:#efe9df,stroke:#9b8a6e,color:#1a1a1a,stroke-dasharray:4 3
    class you owner
    class genesis chief
    class mason,mailman,analyst,desks agent
    class council,helpers advisory
```

Lines are reporting lines: requests for help go up the chart to Genesis, and only Genesis texts your phone. **A line grants nothing.** Genesis runs the place, but it can't read your mail (only the headers of today's important mail), change code or open your data project; it can only ask the agents who can. Each agent's power is its own grants, nothing else:

| Agent | Reports to | Holds by default, at *Do and tell me* | Always asks you | Daily cap |
| --- | --- | --- | --- | --- |
| **Genesis** | you | `web.read` `agora.status` `user.notify` `contractors.ask` `contractors.talk` `mail.brief` `council.convene` `council.research` `world.picture` `world.explain` `chart.make` `owner.watch` `owner.find` `memory.notebook` | `contractors.create` | $5 |
| **The Mason** | Genesis | `world.change` `world.merge` `genesis.ask` `owner.watch` `owner.find` `memory.notebook` | `github.publish` ¹ | $5 · 12 tasks |
| **The Mailman** | Genesis | `mail.read` `mail.draft` `mail.archive` `mail.attachments.save` `genesis.ask` `owner.watch` `owner.find` `memory.notebook` | `mail.unsubscribe` | $3 |
| **The Analyst** | Genesis | `project.read` `project.change` `project.merge` `drops.read` `chart.make` `genesis.ask` `owner.watch` `owner.find` `memory.notebook` | | $5 · 12 tasks |

<sub>¹ The one exception you can make to "always asks": the Mason's settled merges go to your GitHub on their own while the repository is private; otherwise each send waits for your OK. The full list of 28 capabilities, each with its risk and a plain-words description, is in [`data/charter.json`](data/charter.json).</sub>

### What each level allows

You set each agent's level per capability on **Contractors → Permissions**. Each capability carries a risk, and the two together decide what happens (`resolve_level()` in `charter.py`):

| Your level | Reads | Drafts | Changes | Sends, spends, publishes, deletes |
| --- | :-: | :-: | :-: | :-: |
| **Watch** | ✅ | ❌ | ❌ | ❌ |
| **Suggest** | ✅ | ✅ | 💡 | 💡 |
| **Do with my OK** | n/a | n/a | ✋ | ✋ |
| **Do and tell me** | ✅ | ✅ | ✅ and reports to you | ✋ **still asks** |
| *No grant* | no tool | no tool | no tool | no tool |

<sub>✅ acts · ✋ waits for your approval · 💡 filed as a suggestion that nothing carries out · ❌ refused · n/a: asking before every read or draft isn't offered</sub>

### Every action, decided

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 320, "nodeSpacing": 28, "rankSpacing": 38}}}%%
flowchart TD
    want["An agent wants to act"] --> held{{"Granted in charter.json?"}}
    held -->|"no"| none["It never had the tool"]
    held -->|"yes"| level{{"Your level for this agent"}}
    level -->|"Watch"| watch["Reads only"]
    level -->|"Suggest"| suggest["Drafts; a change<br/>becomes a suggestion"]
    level -->|"Do with my OK"| card
    level -->|"Do and tell me"| kind{{"What kind of action?"}}
    kind -->|"read or draft"| acts["Acts"]
    kind -->|"change"| taint{{"Read other people's words<br/>this turn? (mail, web, agents)"}}
    kind -->|"send, spend, publish, delete"| card
    taint -->|"no"| report["Acts, then reports to you<br/>(merges come with Undo)"]
    taint -->|"yes"| card
    card["A card waits for you"] --> stakes{{"Hands over authority?"}}
    stakes -->|"no"| world["You decide in the world"]
    stakes -->|"yes"| outside["Confirmed outside the client:<br/>desktop notification · one-time page<br/>paired phone · your own key"]

    classDef stop fill:#f6d5d5,stroke:#b04040,color:#1a1a1a
    classDef go fill:#d6efd8,stroke:#3c8a46,color:#1a1a1a
    classDef wait fill:#fbe9c4,stroke:#b07d1a,color:#1a1a1a
    classDef ask fill:#24292f,stroke:#8b949e,color:#ffffff
    classDef safe fill:#24292f,stroke:#f5c542,color:#ffffff,stroke-width:2px
    class none,watch stop
    class acts,report go
    class card,suggest,world wait
    class held,level,kind,taint,stakes ask
    class outside safe
```

### Guardrails that don't depend on the model

- **Only you widen authority.** No tool a model can call writes `charter.json`, your permission settings or the list of agents. Level changes come only from the world, after an explicit confirmation, and each is logged (who, when, old → new) in `permissions_log.jsonl`. Raising anything is confirmed outside the 3D client; lowering never needs to be.
- **New agents are drafts.** Genesis can write up a new helper, but nothing exists until you approve that exact draft, and a drafted helper can be granted only `memory.notebook` (`delegation.may_grant`).
- **Reading taints the turn.** Once a turn has read other people's words (an email, a web page, another agent's answer), it can no longer write its notebook or start work on its own, so a hostile email can't plant a note or kick off a job. Your next message starts a clean turn.
- **Code can't approve itself.** Merged world code runs inside the 3D client, so the Mason's changes are checked against an allowlist of the world's own files, and lines that name a decision (approve, grant, undo, pair, publish) or reach programs, the network or the environment are refused (`workspace.py`).
- **Authority is confirmed out of band.** For the same reason, decisions that hand over authority are never taken from the client's own connection. They're confirmed by a desktop notification, a one-time page in your own browser, your paired phone, or a key you bind (Super+Y), which refuses any program the client started.
- **Sandboxed, checked, undoable.** Claude Code runs under bubblewrap in a private copy; a judge reads your words, the server's records and the actual change; a change that goes in by itself comes with Undo.
- **Budgets.** Every agent has a daily dollar cap, and the ones that run tasks a daily task cap.

## Try it free (offline, no account)

You need Git, Python 3.12 or newer, [uv](https://docs.astral.sh/uv/) and **Godot 4.7.2 Standard** on your `PATH` as `godot`, on a computer with a Vulkan GPU.

```sh
git clone https://github.com/cwdes/hyprtown && cd hyprtown
python3 tools/fetch_assets.py                                  # about 730 MB of CC0 art and sound
tools/import_assets.sh                                         # Godot imports it (several minutes the first time)
godot --headless --path . --script tools/bake_environment.gd   # builds the world's scene
AGORA_HOME=~/.hyprtown-demo AGORA_FAKE=1 godot --path .        # play; press Start on a "Not connected" card
```

`AGORA_FAKE=1` makes the server the world starts run an offline test model: sample agents, a sample mailbox, a sample phone and a sample data project, all labelled SAMPLE, costing nothing. A separate `AGORA_HOME` keeps those sample records out of a later real setup. The first `uv run` downloads about 0.5 GB of Python packages, and the first launch compiles shaders, so the first start is slow. You can also run the server yourself in a second terminal: `AGORA_HOME=~/.hyprtown-demo uv run --project sidecar agora-sidecar --fake`.

## Make it real

Each step is optional and adds one part; [SETUP.md](SETUP.md) has the details.

1. **An Anthropic API key** in your keyring, for every real conversation (Genesis, the Mailman, the council, web reading): `secret-tool store --label='Anthropic API key' service anthropic-api-key`.
2. **Claude Code, signed in** (`claude auth login`), plus **bubblewrap** for the sandbox, for the Mason, the Analyst and project desks.
3. **Your own Gmail app password, Telegram bot and `gh` sign-in**, for the Mailman, your phone and publishing.
4. **The world browser** (`tools/build_browser.sh`, Linux x86_64), for the in-world screens and charts.
5. **Voice** (`python3 tools/fetch_voice.py`), for push-to-talk.

Then run the server for real: press Start in the world, or install it to start at every login with `uv run --project sidecar agora-sidecar --install-login-item`.

The Mason, the Analyst and project desks run your own, unmodified Claude Code under your own sign-in. Hyprtown never reads or stores your Claude credentials: it binds Claude Code's own sign-in file into the sandbox, for the CLI alone.

## The agents

| Agent | What it does | Lives in |
| --- | --- | --- |
| **Genesis** | Chief of staff: hands work to the others, follows it up, reads the web, texts your phone, convenes the council | The cliff house |
| **The Mason** | Changes this world's code, shaders and buildings, in a sandboxed copy, through Claude Code or the API | The Well |
| **The Mailman** | Your Gmail (read, sort, draft, tidy-ups you approve) and your public-records requests | The Post |
| **The Analyst** | One private data project of yours, read-only plus tasks you approve; its findings stay in its lab | The Project Lab |
| **Project desks** | One coding agent per repository you register | Their own plots |
| **The council** | Advisory lenses that deliberate in turns, with sources and dissents | The Council Hall |
| **The Workshop** | Not an agent: your own Claude Code sessions, in your own terminal, laid over the building's glass (Hyprland only) | The Workshop |

Each agent is a lasting record (its job, home, permissions, models and a notebook it keeps), not a running process: a model runs only when there is work.

The council's lenses on living people (the Contrarian, the Deployer, the Toolmaker and the Test Stand) are each a method drawn from public sources, not the person; none of those people has any connection to this project. The dossiers, with their sources, are in `data/council/`.

## How work happens

1. **Ask** an agent in words, in the world, by voice or by texting Genesis. It proposes one **job**: your goal, a short plan and its limits.
2. **Approve once**, or not at all where you've let it act on its own. Code changes happen in a private copy and are checked in a sandbox.
3. **Checked against what you asked**: a judge reads your words, the server's records and the actual change, and says pass, fail or needs you.
4. **It comes to you** with the outcome: what it did, what it found, what changed. A change that needs your OK waits for it; one your settings allow goes in by itself, with Undo.

What each agent may do at each step, and who has to confirm it, is in [How access works](#how-access-works) above.

## Platforms

| Platform | Status |
| --- | --- |
| Linux, Arch with Hyprland (Omarchy) | Developed and tested here |
| Other Linux desktops | Should work, except the Hyprland-only parts below; untested |
| macOS | Untested. The world and the server have macOS code paths, but the sandboxed agent work doesn't run there |
| Windows | Unsupported |

- **Linux only (bubblewrap):** every Claude Code run (the Mason on Claude Code, the Analyst, project desks), the Mason's Blender builds, and sandboxed pictures and previews (these also need Wayland). bubblewrap needs unprivileged user namespaces, which some distributions turn off.
- **Linux x86_64 only:** the world browser, so the B panel, Home's office screen and TV, the agent screens and every in-world chart.
- **Hyprland only:** the Workshop's terminal over the glass (foot, tmux and `hyprctl`).

## Hardware and sizes

- **GPU:** Vulkan, Forward+ renderer. Tuned on an AMD RX 9070 XT at 2560×1440, where the Ultra preset holds 60 fps. **F9** cycles the graphics presets (Fast, High, Ultra), so a smaller GPU can run a lighter one.
- **CPU and memory:** voice runs on the CPU and holds about 1 GB once warmed.

| On disk | Size |
| --- | --- |
| The repository | about 245 MB (229 MB of it the world's own models and textures) |
| Fetched art and sound (`assets/external/`) | about 730 MB |
| Godot's import cache (`.godot/`) | about 1 GB |
| The server's Python environment (`sidecar/.venv`) | about 0.56 GB |
| Voice models (optional) | about 0.84 GB |
| The world browser's build and CEF (optional) | 2.5 GB or more |
| **Total without the optional parts** | **about 2.5 to 3 GB** |

## Costs

- **`--fake`** costs nothing.
- **With an API key**, each agent has a daily budget in `data/charter.json`, which you can lower on the Permissions page: Genesis $5, the Mason $5 (and 12 Claude Code tasks a day), the Mailman $3, the Analyst $5 (and 12 tasks). Genesis's check-ins are capped at $1 a day and your texts with it at $3. A council session is capped at $2, and the council at $6 a day.
- **Claude Code runs** use your Claude plan's usage, shared with your own use of it, not per-token API billing.

## In the world

| Control | Action |
| --- | --- |
| WASD (Shift to run), Space, right mouse | Walk, jump, look |
| 1 – 9 | Travel: 1 Home, then whoever lives at each place |
| E | Talk to the agent in front of you, sit, open what's brought to you |
| J | Work: what needs you, what's under way and what came back |
| V (hold) | Talk by voice |
| G / F | Talk to Genesis while it walks with you / it walks with you or stays |
| C | Use the screen in view |
| B | Your own browser in a panel |
| F8 / F9 / F11 | Hide the interface / cycle the graphics presets / fullscreen |
| Esc | Close the window and return to the world |

**?** has the controls, a map, and the display and sound settings.

## The code

```text
data/            charter.json (permissions), models.json, personas/, council/, projects.json, the world seed
scripts/nordic/  the world's modules (scripts/nordic/layout.gd is its plan)
scripts/ui/      the 2D interface: kit, shell and chrome, chat, pages/
scripts/browser/ the world browser's screens; browser/ its Rust (GDExtension and CEF host)
sidecar/         the Hyprtown server (the agora_sidecar package) and its tests
tools/           bake, tests, look development, the Blender scripts that make every model (tools/blender/)
assets/          the world's own models, textures and fonts; assets/manifest.json lists what is fetched
```

Runtime data (conversations, notebooks, approvals, jobs, runs, mail, browser profiles) lives in `~/.agent-agora` (or `AGORA_HOME`), never in git. Internal names still say "agora" (`agora_sidecar`, `AGORA_*`); that was the project's working name.

Comments throughout the code cite numbered decisions ("DECISIONS 272") and design documents under `docs/`. Those point to a private design log that isn't part of this copy.

```sh
uv run --project sidecar python -m unittest discover -s sidecar/tests   # the server's tests
tools/run_tests.sh                                                      # the world's tests, headless
```

Never point a test at your live server or `~/.agent-agora`: use `--fake` with a throwaway `AGORA_HOME`, or `AGORA_PORT=1`.

## Licence

MIT ([LICENSE](LICENSE)) covers the code and the assets made in this repository (the models, atlases and textures in `assets/nordic/`, which the scripts in `tools/blender/` build). The exceptions are the fonts in `assets/fonts/` (SIL OFL 1.1 and Apache 2.0, each with its licence), the third-party text recorded in `sidecar/tests/fixtures/`, and the CC0 art and sound that `tools/fetch_assets.py` downloads, which isn't in the repository. [CREDITS.md](CREDITS.md) lists every source.
