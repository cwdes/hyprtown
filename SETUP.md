# Setup

Everything here is optional beyond the free path in the [README](README.md). Each part says what it needs and what happens without it. Commands run from the repository's root.

## Requirements

- **Godot 4.7.2 Standard** (no .NET) as `godot` on your `PATH`. With [mise](https://mise.jdx.dev/): `mise use -g godot@4.7.2-stable`. `AGORA_GODOT` names another binary; on macOS the app in `/Applications` is found by itself.
- **uv**, which installs the server's Python (3.11 or newer) and packages on the first `uv run`.
- **Git**, for the agents' private copies and merges.
- **bubblewrap** on Linux (`sudo pacman -S bubblewrap` on Arch), for every sandboxed check, picture and Claude Code run. It needs unprivileged user namespaces. Without it, the checks say they didn't run and nothing merges.
- Optional: the **Claude Code** CLI (`claude`), signed in; the **GitHub CLI** (`gh`); **Blender** 4.2 or newer, only to rebuild models.

## The art and the world's scene

```sh
python3 tools/fetch_assets.py            # downloads what's missing into assets/external/ (about 730 MB, all CC0)
python3 tools/fetch_assets.py --verify   # re-checks sizes and checksums
tools/import_assets.sh                   # Godot imports it (several minutes the first time)
godot --headless --path . --script tools/bake_environment.gd   # scenes/nordic_environment.scn, generated, not committed
```

Without the art the world still loads, but agents have no bodies and props show as magenta markers. Bake again after changing anything under `scripts/nordic/`; the server bakes by itself after it merges a change to the world.

## The server

The world talks to the server at `ws://127.0.0.1:8765` (`AGORA_PORT` changes it). It binds to localhost only and writes a fresh token to `~/.agent-agora/sidecar.token` on every start, which the world must present.

Store your Anthropic API key in your keyring once. The command asks for it, so it never lands in your shell history:

```sh
secret-tool store --label='Anthropic API key' service anthropic-api-key   # Linux: the Secret Service (GNOME Keyring or KWallet), unlocked
security add-generic-password -U -a "$USER" -s anthropic-api-key -w      # macOS: the Keychain
```

`ANTHROPIC_API_KEY` in the server's environment works too. Then:

```sh
uv run --project sidecar agora-sidecar                        # in a terminal (Ctrl-C stops it)
uv run --project sidecar agora-sidecar --fake                 # the offline test model (or AGORA_FAKE=1)
uv run --project sidecar agora-sidecar --install-login-item   # start at every login (--status, --uninstall-login-item, --dry-run)
```

Or press **Start** on any "Not connected" card in the world. On Linux the login item is a systemd user unit, `agora-sidecar.service`; on macOS a LaunchAgent. It records the `PATH` it found (uv, git, gh, claude, Godot) and never the key, so install it again after upgrading any of those.

| Setting | Default | What it does |
| --- | --- | --- |
| `AGORA_HOME` | `~/.agent-agora` | Every record: conversations, notebooks, approvals, jobs, runs, mail settings |
| `AGORA_PORT` | `8765` | The server's port; tests use `1` so they never reach a live server |
| `AGORA_FAKE` | unset | `1` runs the offline test model, as `--fake` does; the world's Start passes it on |
| `AGORA_REPO` | this checkout | The repository the Mason's tasks work on and merge into |
| `AGORA_GODOT` | `godot` on the `PATH` | The Godot binary the sandboxed checks run (the real file, not a launcher shim) |
| `AGORA_LAB_PROJECT` | `~/Projects/data-project` | The Analyst's project folder |
| `AGORA_MODEL` | `claude-opus-5-5` | The model for the Mason's tasks through the API; each agent's own models are in `data/models.json` |
| `AGORA_TASK_BUDGET_USD` / `AGORA_TASK_BUDGET_MAX` | `5` / `20` | The default and largest spending cap for an API task |
| `AGORA_PUBLISH_ON_ITS_OWN` | `1` | `0`: every publish to GitHub asks first |

## The Mason and Claude Code

The Mason changes this world in a private copy (`~/.agent-agora/worktrees/<run>`, branch `builder/<run>`). Its checks bake the world, run the smoke test and walk the player between the landmarks, all in the sandbox, and it photographs its change for your review. Merging needs a clean working copy on the branch the task started from.

With Claude Code signed in (`claude auth login`), the Mason, the Analyst and project desks run your own, unmodified Claude Code, confined by bubblewrap to their private copy, under your plan's usage. Without it the Mason uses the API engine instead. On Linux, pictures and previews also need the server to run inside your Wayland session.

The Mason's new buildings are Blender scripts it writes under `tools/blender/mason/`, built only in the sandbox; `tools/blender/mason/GUIDE.md` is its guide, and `tools/blender/mason.sh <name>` rebuilds one by hand in the same sandbox. Never run those scripts with `blender --python`.

In a linked git worktree, `tools/godot_path.sh` writes an untracked `override.cfg` that names that checkout's Godot windows "Hyprtown (agent)", so a window rule can keep agents' windows apart from yours.

## The Analyst's project

The Analyst works on one private data project, read-only plus tasks you approve. Point it at a folder with `AGORA_LAB_PROJECT`, or use `~/Projects/data-project`. The project's entry is in `data/projects.json`; it must be a git repository with a `.gitignore` that keeps `data/raw/` and `outputs/` out of git. The Lab draws only from the project's own files:

- `outputs/dashboard/*.csv`, the aggregates its scripts export: `headline.csv` (metric, value), `value_hist.csv` (value_bin, rows, series), `weekly.csv` (week, rows), `top_groups.csv`, `checks.csv` (check, what_it_flags, confirmed, known, flag_rate), `group_period.csv` (group, period, share, rows), and optionally `duplicates.csv`, `bursts.csv` and `gaps.csv`;
- `outputs/board.json`, the pin board: cards (id, kind, label, detail, sources) and strings (from, to, why, sources);
- `outputs/names.csv`, a gitignored list (a `name` column) that the "No private names" check keeps out of committed files;
- `findings/*.md`, the write-ups, and `docs/requests/README.txt`, the records-request tracker.

`data/lab_sample/` is an invented sample in this shape; the offline server uses it.

## Project desks

Ask Genesis to add a project: it fills a rubric from your conversation (what the project is, what its agent may change, its checks) into `~/.agent-agora/projects/<id>.md`, and files one card with the exact entry and a dry run of its checks. Adding a desk always waits for you. Your desks are kept in `~/.agent-agora/projects.json`.

## The Mailman (Gmail)

1. Turn on 2-Step Verification for your Google account (myaccount.google.com/security).
2. Create an app password at myaccount.google.com/apppasswords, named "Hyprtown". Google shows it once.
3. Write your address in the Mailman's **Mail** tab.
4. Store the app password in your keyring, in a terminal, never in a chat or a file:

   ```sh
   secret-tool store --label='Gmail app password' service agora-gmail account you@gmail.com   # Linux
   security add-generic-password -s agora-gmail -a you@gmail.com -w                              # macOS
   ```

The Mailman reads over IMAP, sorts, drafts and proposes tidy-ups; sending, archiving and deleting wait for you. With `--fake` it reads a made-up mailbox.

## Your phone (Telegram)

1. In Telegram, message [@BotFather](https://t.me/BotFather), send `/newbot` and answer its two questions. It replies with the bot's token.
2. Store the token in your keyring:

   ```sh
   secret-tool store --label='Telegram bot token' service agora-telegram-bot account agora   # Linux
   security add-generic-password -s agora-telegram-bot -a agora -w                            # macOS
   ```

3. In the world, About → Phone → **Pair your phone**, and follow its steps.

While you're away, what needs you reaches the one paired chat as fixed messages with Approve and Reject buttons, which go through the same checks as in the world. You can text Genesis any time. A morning brief is on at 08:00 by default (About → Phone).

## Publishing to GitHub

With `gh` signed in, the server checks whether your repository is private before each push. To a private repository, the Mason's settled merges publish on their own and tell you; a public one, or one it can't check, asks first. It pushes fast-forward only, never forced. `git push` must work without a prompt (a credential helper, `gh auth setup-git`, or an ssh key). With `--fake`, nothing is fetched or pushed.

## The world browser

`tools/build_browser.sh` (Linux x86_64) builds the Rust extension and its Chromium host (CEF), downloaded at build time. It needs Rust, a C toolchain, curl and bzip2, and about 2.5 GB. It powers the B panel, Home's office screen and TV, the agent screens and the in-world charts; without it they say the browser isn't built. Your own browser's profile is separate from the agents', and no agent can use or see it.

## Voice

```sh
python3 tools/fetch_voice.py            # Whisper small.en (speech to text) and Kokoro-82M (text to speech), about 0.84 GB
python3 tools/fetch_voice.py --verify   # re-checks them
```

Hold **V** to talk. Both models run locally on the CPU. The microphone opens only while the key is held, and no audio is kept. Cloud speech (OpenAI) is optional: store an OpenAI key with `secret-tool store --label='OpenAI API key' service openai-api-key`.

## The confirm key

The few decisions that hand over authority are confirmed outside the game: a desktop notification (`notify-send`), or a key you bind. Bind one to the confirm client, for example Super+Y in Hyprland:

```text
bind = SUPER, Y, exec, /usr/bin/python3 -I <checkout>/sidecar/agora_sidecar/confirm_key.py      # hyprland.conf
o.bind("SUPER + Y", "Hyprtown: confirm the waiting request", "/usr/bin/python3 -I <checkout>/sidecar/agora_sidecar/confirm_key.py")   # Lua config
```

`uv run --project sidecar agora-sidecar --confirm` does the same. The server checks that the request comes from your own user, never the game, then answers with a notification. `AGORA_CONFIRM_KEY` changes the key's name in the words the cards show.

## Tests

```sh
uv run --project sidecar python -m unittest discover -s sidecar/tests                # the server's tests
uv run --project sidecar python -m unittest discover -s sidecar/tests -p 'test_lab.py'   # one module
tools/run_tests.sh                     # the world's tests, headless (bakes the world first if it's missing)
tools/run_tests.sh lab_test talk_test  # just these
```

Every test stays off a live server: the Godot tests set `AGORA_PORT=1` themselves, and the server's tests make their own throwaway homes. For an end-to-end run, start a `--fake` server on a spare port with a throwaway `AGORA_HOME`, and give the world the same home.
