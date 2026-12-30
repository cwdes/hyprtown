<div align="center">

# Hyprtown

**A world in place of a desktop.**<br>
Hyprtown replaces the OS's visual layer with a living, interactive world. AI agents live in it and do your work, you talk to it by voice, the agents rebuild it on request, and real 2D screens are still there for everything else.

[![Python](https://img.shields.io/badge/Python-3.12+-3776ab?logo=python&logoColor=white)](sidecar/pyproject.toml)
[![Rust](https://img.shields.io/badge/Rust-Chromium_host-b7410e?logo=rust&logoColor=white)](browser/)
[![Godot 4.7](https://img.shields.io/badge/Godot-4.7-478cbf?logo=godotengine&logoColor=white)](https://godotengine.org)
[![Blender](https://img.shields.io/badge/Blender-every_model_scripted-e87d0d?logo=blender&logoColor=white)](tools/blender/)
[![Linux](https://img.shields.io/badge/Linux-Hyprland-1793d1?logo=linux&logoColor=white)](#requirements)
[![MIT licence](https://img.shields.io/badge/licence-MIT-2ea44f)](LICENSE)

</div>

![The lodge at dusk, seen from the boardwalk across the water, with the falls and Genesis's cliff house on the ledge above](.github/media/hero.jpg)

<p align="center"><sub>Home, the lodge, at dusk, with Genesis's cliff house lit on the ledge above. Every picture and clip on this page was rendered by Hyprtown's own tools.</sub></p>

> [!NOTE]
> A personal project I tinker with from time to time. Issues and pull requests are welcome. Not affiliated with Anthropic; Claude and Claude Code are trademarks of Anthropic.

## The idea

Operating systems still draw the same fixed picture: windows, icons and a cursor, made for one person clicking through one app at a time. Once agents do much of the work, that picture hides what matters: who is doing what, what each may do, and what is waiting on you.

Hyprtown swaps it for a **non-deterministic interface**: not a layout someone designed once, but a world that agents keep generating and changing as you use it.

- **A world, not windows.** Every agent has a home and a body, and the system's state is the scenery. Who's busy, who's carrying what to whom, what's waiting at your door: you can see it without opening anything.
- **It rebuilds itself.** Ask Genesis for a new helper and it drafts one; once you approve it, it moves in. Ask for a building and the Mason designs and builds it. Changes load into the world while you're in it, with Undo.
- **Voice first, 2D when you want it.** Hold V and talk. Walk up to a screen and it's a real browser; open one in a panel anywhere; lay your own terminals over a building's glass. Anything you'd do on a PC still fits.

A local server (`sidecar/`) holds every record, runs the agents and enforces what each may do. The world draws only what the server reports, so what you see is the real state: an agent at its desk is a job running.

## Under the hood

- **Chromium inside the world.** A CEF browser host written in Rust runs as its own process. It talks to the Godot client over a socket pair (no port, no socket file) and hands its pixels over through shared memory. It drives a 100-inch office screen, an 85-inch TV with its sound placed in the room, a panel you can open anywhere (B) and full screen (F11). Browser games run at your monitor's refresh rate.
- **A world that builds itself.** The Mason writes Blender scripts for new buildings and runs them in a bubblewrap sandbox: no network, no home folder. The models are checked as data before the merge, drafted agents can move into them, and merged changes load into the running world in place.
- **Permissions as architecture.** One charter that only you edit: four trust levels, risk classes that always ask, a per-turn guard against prompt injection, and authority confirmed outside the 3D client. It's visible, too: the Mailman's jetty and boat exist while it holds mail permissions, Genesis's radio mast while it may text your phone, an amber lamp wherever an agent must ask first. See [How access works](#how-access-works).
- **Jobs and handoffs.** Every request becomes one job that you approve once, and a judge checks the result against your words. Agents hand work to each other along declared routes, walking it across the world.
- **Real work, sandboxed.** Code runs through your own Claude Code, under bubblewrap, in a private copy. Whatever goes in by itself comes with Undo.
- **Generated from code.** Every model, atlas and texture is built by Python in Blender (about 23k lines in `tools/blender/`). The islands, ways and interiors are laid out in GDScript and baked.
- **Local voice.** Speech recognition (faster-whisper) and agent voices (Kokoro) run on the CPU.
- **The stack.** A Python asyncio WebSocket server (88 modules), a Godot 4.7 client (about 99k lines of GDScript and 38 shaders) and about 6k lines of Rust. 892 server unit tests (886 pass and 6 skip on Python 3.12) and 54 headless world tests.

## Make it yours

![The same view at dusk, in soft overcast, and in rain](.github/media/looks.jpg)

<p align="center"><sub>The same place at dusk, in overcast and in rain.</sub></p>

- **Ask for it.** The Mason changes the world's code, shaders, interface and buildings in a sandboxed copy. A change that passes its checks goes in with before-and-after pictures and Undo.
- **New residents.** Genesis drafts new agents (a name, a job, permissions). Each one exists once you approve it, and moves onto a free plot or into a building the Mason made.
- **Light, weather, quality.** Overcast or dusk; calm, changing or rain, in the **?** sheet. **F9** cycles the Fast, High and Ultra presets.

## A look around

<table>
<tr>
<td width="50%" valign="top"><img src=".github/media/genesis-panel.webp" alt="Genesis's chat window growing out of its body: Ask Genesis anything, with suggestions and the agent bar below"><br><sub><b>Talk to an agent.</b> Its window grows out of its body. This one runs against the offline test model, so the replies are canned.</sub></td>
<td width="50%" valign="top"><img src=".github/media/mason-at-work.webp" alt="The Mason striding back through its hall to its desk as a job starts"><br><sub><b>Work you can watch.</b> A sample job starts and the Mason strides back to its desk; its nameplate turns to "at work".</sub><br><br><img src=".github/media/mailman-errand.webp" alt="The camera following the Mailman out of the Post and along the lantern-lit boardwalk"><br><sub><b>Agents hand work to each other.</b> The Mailman carries a sample records delivery from the Post to the Analyst's lab.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src=".github/media/office-screen.jpg" alt="A live web page on the office's 100-inch wall screen, seen from the desk"><br><sub><b>A real browser on the wall.</b> The office's 100-inch screen in use from the desk: Chromium, run from Rust, showing a live page.</sub></td>
<td width="50%" valign="top"><img src=".github/media/tv.jpg" alt="The living room's TV above a low cabinet, beside the fireplace, showing a web page"><br><sub><b>And a TV.</b> The living room's 85-inch screen, with its sound placed in the room. Watch, browse or play.</sub></td>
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

## Try it (offline and free)

You need Git, Python 3.12 or newer, [uv](https://docs.astral.sh/uv/), **Godot 4.7.2 Standard** on your `PATH` as `godot`, and a Vulkan GPU.

```sh
git clone https://github.com/cwdes/hyprtown && cd hyprtown
python3 tools/fetch_assets.py                                  # about 730 MB of CC0 art and sound
tools/import_assets.sh                                         # Godot imports it (several minutes the first time)
godot --headless --path . --script tools/bake_environment.gd   # builds the world's scene
AGORA_HOME=~/.hyprtown-demo AGORA_FAKE=1 godot --path .        # play; press Start on a "Not connected" card
```

`AGORA_FAKE=1` runs an offline test model with sample agents, mail, phone and data, all labelled SAMPLE and free. The first start is slow: it downloads about 0.5 GB of Python packages and compiles shaders.

## Make it real

Each part is optional; [SETUP.md](SETUP.md) has the details.

1. **An Anthropic API key** in your keyring, for real conversations: `secret-tool store --label='Anthropic API key' service anthropic-api-key`.
2. **Claude Code**, signed in, and **bubblewrap**, for the Mason, the Analyst and project desks. Hyprtown never reads your Claude credentials; the sandbox binds Claude Code's own sign-in for the CLI alone.
3. **Gmail, Telegram and `gh`**, for the Mailman, your phone and publishing.
4. **The world browser**: `tools/build_browser.sh`.
5. **Voice**: `python3 tools/fetch_voice.py`.

Then press Start in the world, or have the server start at login: `uv run --project sidecar agora-sidecar --install-login-item`.

## The agents

| Agent | What it does | Lives in |
| --- | --- | --- |
| **Genesis** | Chief of staff: hands out work, follows it up, reads the web, texts your phone, convenes the council | The cliff house |
| **The Mason** | Changes this world's code, shaders and buildings in a sandboxed copy | The Well |
| **The Mailman** | Your Gmail (read, sort, draft, approved tidy-ups) and public-records requests | The Post |
| **The Analyst** | One private data project: read-only, plus tasks you approve | The Project Lab |
| **Project desks** | One coding agent per repository you register | Their own plots |
| **The council** | Advisory lenses that deliberate with sources and dissents; they never act | The Council Hall |
| **The Workshop** | Not an agent: your own Claude Code sessions in your terminal, laid over the building's glass (Hyprland) | The Workshop |

The council's lenses on living people are methods drawn from public sources, not the people, who have no connection to this project; the dossiers are in `data/council/`.

## Requirements

- **Platforms:** Linux, developed on Arch with Hyprland (Omarchy). Other Linux desktops should work (untested), apart from the Hyprland-only Workshop. Sandboxed agent work needs bubblewrap, and the world browser is Linux x86_64 only. macOS is untested; Windows is unsupported.
- **Hardware:** a Vulkan GPU. Ultra holds 60 fps at 2560×1440 on an RX 9070 XT, and lighter presets are one key away. Voice holds about 1 GB of RAM.
- **Disk:** about 2.5 to 3 GB, plus 0.84 GB for voice and 2.5 GB or more for the browser if you want them.
- **Costs:** `--fake` is free. With an API key, each agent has a daily cap you can lower ($3 to $5 by default, in `data/charter.json`). Claude Code runs use your Claude plan.

<details>
<summary><b>Controls</b></summary>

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

</details>

## The code

```text
sidecar/         the server (the agora_sidecar package) and its tests
data/            charter.json (permissions), agent-comms-org.json (routes), personas/, council/, projects.json
scripts/nordic/  the world's modules (layout.gd is its plan)
scripts/ui/      the 2D interface: shell, chat, pages
scripts/browser/ the in-world screens; browser/ the Rust CEF host and GDExtension
tools/           bake, tests, renders, and the Blender scripts that make every model (tools/blender/)
assets/          the world's own models, textures and fonts; assets/manifest.json lists what is fetched
```

Runtime data lives in `~/.agent-agora` (or `AGORA_HOME`), never in git. "Agora" was the working name, so internal names still use it. Comments cite numbered design decisions ("DECISIONS 272") from a log that isn't in this repo.

## Contributing

Pull requests are welcome. Run the tests first, and never point one at your live server or `~/.agent-agora`: use `--fake` with a throwaway `AGORA_HOME`, or `AGORA_PORT=1`.

```sh
uv run --project sidecar python -m unittest discover -s sidecar/tests   # the server's tests
tools/run_tests.sh                                                      # the world's tests, headless
```

## Licence

[MIT](LICENSE), for the code and for the models, atlases and textures that `tools/blender/` builds. The fonts (SIL OFL 1.1 and Apache 2.0), the third-party text in `sidecar/tests/fixtures/` and the fetched CC0 art and sound keep their own licences; [CREDITS.md](CREDITS.md) lists every source.
