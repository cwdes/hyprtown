"""A project desk's API keys (DECISIONS 222): the owner's keys that only that desk's sandboxed scripts see, as
environment variables. Keyed government APIs (api.data.gov, the Census API) refuse requests without one, so a desk's
scripts fell back to copying Wikipedia tables.

- Which keys a desk gets: its entry's network.keys, names only (NOAA_API_KEY), set only by the owner (projects.widen
  on a project.access card they approve, or their own edit of projects.json).
- Where a value lives: only the owner's keyring (vault.py), stored by the owner from a terminal with store_command(),
  which asks for it, so it never lands in shell history, a file, a chat or git. The item: service agora-desk-key,
  account <desk id>.<NAME>, so one desk's key is never another's.
- Who sees it: the desk's script runs only (lab_tasks.run_script), and only when the entry gives them the internet. The
  server looks it up just before the run, keeps it in memory, and hands it to bubblewrap through a pipe
  (sandbox_linux.project_command's secrets_fd: `--args`, so it is never on a command line anyone can list); the
  script sees an environment variable. Never Claude Code (its own sandbox and environment hold no key), never the desk's
  checks or Node runs, never a log, an event or a record.
- What the model could still see, closed as far as plain text goes: what a script prints is redacted before it reaches
  the run's log or Claude Code (redact()), and each file a run writes is scrubbed (scrub_files()), the key replaced by
  [NAME], as written and URL-encoded. A script written to disguise a key (encoded some other way) could still show it,
  and a script with the internet could send it anywhere while the run works (DECISIONS 223); a key is the owner's free
  API key for public data, which they can revoke.

Enforcement code (credentials and token handling, DECISIONS 68): a change here waits for the owner's review.
"""
from __future__ import annotations

import mmap
import os
import re
import subprocess
from collections.abc import Callable, Mapping
from pathlib import Path
from urllib.parse import quote

from . import vault

SERVICE = "agora-desk-key"
LOOKUP_TIMEOUT = 30.0
NAME = re.compile(r"^[A-Z][A-Z0-9_]{0,58}_(?:KEY|TOKEN)$")  # projects.KEY_NAME
VALUE = re.compile(r"[\x21-\x7e]{8,1024}")  # printable, no spaces: anything else isn't used


def account(project_id: str, name: str) -> str:
    return f"{project_id}.{name}"


def store_command(project_id: str, name: str, platform: str | None = None) -> str:
    """What the owner runs in a terminal to store (or replace) this desk's key. It asks for the key itself."""
    return vault.store_command(SERVICE, account(project_id, name), label=f"{name} for the {project_id} desk",
                               replace=True, platform=platform)


def lookup(project_id: str, name: str, *, run: Callable[..., subprocess.CompletedProcess] = subprocess.run,
           timeout: float = LOOKUP_TIMEOUT, environ: Mapping[str, str] = os.environ,
           platform: str | None = None) -> str | None:
    """This desk's key from the owner's keyring (no shell, a time limit, nothing of the server's environment but PATH
    and the session bus), or None when there is none, it can't be read, or it doesn't look like a key. Never logged."""
    if not vault.supported(platform) or not NAME.match(name):
        return None
    env = {"PATH": environ.get("PATH", "/usr/bin:/bin"), **vault.session_env(environ, platform)}
    try:
        found = run(vault.lookup_argv(SERVICE, account(project_id, name), platform), capture_output=True, text=True,
                    timeout=timeout, env=env, stdin=subprocess.DEVNULL)
    except (OSError, subprocess.SubprocessError):
        return None
    value = (found.stdout or "").strip() if found.returncode == 0 else ""
    return value if VALUE.fullmatch(value) else None


def values(desk: dict, find: Callable[[str, str], str | None] = lookup) -> tuple[dict[str, str], list[str]]:
    """({name: value} for each of the desk's keys found in the keyring, [names not found]). None for a desk whose
    scripts don't get the internet: a key there would reach nothing."""
    names = list((desk.get("network") or {}).get("keys") or ())
    run = desk.get("run") or {}
    if not names or not run.get("network"):
        return {}, []
    found, missing = {}, []
    for name in names:
        value = find(desk["id"], name) if NAME.match(name) else None
        if value:
            found[name] = value
        else:
            missing.append(name)
    return found, missing


def _forms(keys: Mapping[str, str]) -> list[tuple[str, str]]:
    """Each key as it could appear in text (as is, URL-encoded), longest first, with what replaces it."""
    forms = []
    for name, value in keys.items():
        for form in {value, quote(value, safe="")}:
            forms.append((form, f"[{name}]"))
    return sorted(forms, key=lambda pair: -len(pair[0]))


def redact(text: str, keys: Mapping[str, str]) -> str:
    """text without any of these keys in it."""
    for form, shown in _forms(keys):
        text = text.replace(form, shown)
    return text


def scrub_files(folder: Path, relatives: list[str], keys: Mapping[str, str]) -> list[str]:
    """Each of these files (written by a run, under folder: regular files only, never through a link) with any of the
    keys in it rewritten without them. Returns the ones it changed."""
    if not keys:
        return []
    forms = [(form.encode(), shown.encode()) for form, shown in _forms(keys)]
    real = os.path.realpath(folder)
    changed = []
    for relative in relatives:
        path = Path(folder) / relative
        if path.is_symlink() or not path.is_file() or os.path.commonpath([os.path.realpath(path), real]) != real:
            continue
        try:
            with path.open("rb") as handle:
                if os.fstat(handle.fileno()).st_size == 0:
                    continue
                with mmap.mmap(handle.fileno(), 0, access=mmap.ACCESS_READ) as view:
                    if not any(view.find(form) >= 0 for form, _shown in forms):
                        continue
            data = path.read_bytes()
            for form, shown in forms:
                data = data.replace(form, shown)
            path.write_bytes(data)
            changed.append(relative)
        except (OSError, ValueError):  # couldn't be scrubbed: it goes rather than show a key
            try:
                path.unlink()
                changed.append(relative)
            except OSError:
                pass
    return changed
