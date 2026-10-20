# Hyprtown

Hyprtown is a small 3D world, made in Godot, in which AI agents do real work on your computer. Each agent lives in its own concrete-and-glass pavilion on islands between a fjord and the open sea. You ask one in plain words; it proposes a job, you approve it once, and when the work is done or it needs you, the agent walks over to tell you. A local server (`sidecar/`) holds every record, runs the agents and enforces what each of them may do.

**Status: a finished experiment.** It is published as it was left. It isn't maintained, and pull requests aren't being accepted. Fork it freely under the [MIT licence](LICENSE).

An independent project, not made by, affiliated with or endorsed by Anthropic. Claude and Claude Code are trademarks of Anthropic.

## Try it free (offline, no account)

You need Git, Python 3, [uv](https://docs.astral.sh/uv/) and **Godot 4.7.2 Standard** on your `PATH` as `godot`, on a computer with a Vulkan GPU.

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

`data/charter.json` says which capabilities each agent may hold. You set each one's level on **Contractors → Permissions**: Watch, Suggest, Do with my OK, or Do and tell me. Sending, spending, deleting, publishing and raising permissions always ask. No agent has a tool that changes its own permissions, and the few decisions that hand over authority are confirmed outside the game (a desktop notification, or a key you bind).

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
