"""Durable per-contractor records, kept outside the repository.

Layout under AGORA_HOME (default ~/.agent-agora):

    sidecar.token                 shared secret the Godot client must present
    contractors.json              contractors created through approvals
    approvals.json                every approval request and its decision
    contractors/<id>/transcript.jsonl   API messages, append-only
    contractors/<id>/usage.jsonl        what each turn's model calls used and cost (spend.py)
    contractors/<id>/memory.md          one note per line; hand-editable
    chat_spend.json                     each day's cost of conversations (spend.py)

Each contractor can only read and write its own directory. Nothing here is
committed to git.

The append-only logs (transcripts here, run logs in runs.py) are read with read_log(): a line a
crash or a full disk left half-written is set aside in <log>.corrupt beside the log, never a
reason for the server not to start or for a conversation to fail.
"""
from __future__ import annotations

import json
import logging
import os
import re
import secrets
from pathlib import Path
from typing import Callable

REPO_ROOT = Path(__file__).resolve().parents[2]
_ID = re.compile(r"^[a-z0-9-]+$")
log = logging.getLogger("agora")


def sample_pace() -> float:
    """Seconds the offline test server's made-up work takes per step when a film or a demo asks it to look like work
    (AGORA_SAMPLE_PACE: tools/review_motion.sh --server films the agents at work against a --fake server). Never read
    by a live server's real work; 0 (no wait) unless set, at most 60."""
    try:
        return max(0.0, min(float(os.environ.get("AGORA_SAMPLE_PACE", "0") or 0), 60.0))
    except ValueError:
        return 0.0


def agora_home() -> Path:
    home = Path(os.environ.get("AGORA_HOME", Path.home() / ".agent-agora"))
    home.mkdir(parents=True, exist_ok=True)
    return home


def write_token(token: str | None = None) -> str:
    """Create a fresh token each launch so only processes that can read the user's files connect."""
    token = token or secrets.token_urlsafe(32)
    path = agora_home() / "sidecar.token"
    path.unlink(missing_ok=True)
    # Created owner-only from the start, never briefly world-readable. Windows ignores the mode;
    # the user profile's ACLs protect it there.
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        handle.write(token)
    return token


def write_json(path: Path, data) -> None:
    """Write via a temp file so a crash never leaves half a record behind."""
    temp = path.with_suffix(path.suffix + ".tmp")
    temp.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    os.replace(temp, path)


def _line(record) -> bytes:
    return (json.dumps(record, ensure_ascii=False) + "\n").encode("utf-8")


def set_aside(path: Path, kept: list, lines: list[bytes], why: str = "damaged") -> None:
    """Move lines out of a log into <log>.corrupt, where they can still be read, and write the log again with
    only `kept`, whole lines each, so the next append starts on a line of its own."""
    if lines:
        with path.with_name(path.name + ".corrupt").open("ab") as handle:
            handle.writelines(line if line.endswith(b"\n") else line + b"\n" for line in lines)
        log.warning("set %d %s line%s of %s aside in %s.corrupt", len(lines), why, "s" if len(lines) != 1 else "",
                    path, path.name)
    temp = path.with_name(path.name + ".tmp")
    temp.write_bytes(b"".join(_line(record) for record in kept))
    os.replace(temp, path)


def read_log(path: Path, valid: Callable[[object], bool]) -> list:
    """Every record of an append-only JSON-lines log. A line that isn't a valid record, such as the torn last
    line of a crash or a full disk, is skipped and set aside (set_aside); the rest is read as it was."""
    try:
        data = path.read_bytes()
    except FileNotFoundError:
        return []
    records, damaged = [], []
    for raw in data.splitlines(keepends=True):
        if not raw.strip():
            continue
        try:
            record = json.loads(raw.decode("utf-8"))
        except ValueError:  # includes a character cut in half
            record = None
        if record is not None and valid(record):
            records.append(record)
        else:
            damaged.append(raw)
    if damaged or (data.strip() and not data.endswith(b"\n")):
        set_aside(path, records, damaged)
    return records


def _is_message(record) -> bool:
    return isinstance(record, dict) and record.get("role") in ("user", "assistant", "system") and "content" in record


def _unanswered(message: dict) -> bool:
    """A message a conversation can't end on: the model's tool calls without their results, or the server's
    context for a turn with no reply after it. The API refuses the next turn after either."""
    if message["role"] == "system":
        return True
    content = message["content"]
    return message["role"] == "assistant" and isinstance(content, list) and any(
        isinstance(block, dict) and block.get("type") == "tool_use" for block in content)


class ContractorStore:
    """Transcript and memory for exactly one contractor."""

    def __init__(self, contractor_id: str):
        if not _ID.match(contractor_id):
            raise ValueError(f"invalid contractor id: {contractor_id!r}")
        self.dir = agora_home() / "contractors" / contractor_id
        self.dir.mkdir(parents=True, exist_ok=True)
        self.transcript_path = self.dir / "transcript.jsonl"
        self.memory_path = self.dir / "memory.md"

    # Transcript: stored exactly as sent to the API so thinking blocks replay unchanged.
    def load_messages(self) -> list[dict]:
        messages = read_log(self.transcript_path, _is_message)
        # A turn cut short while it was saved (the crash that tore a line) can end the transcript on a message
        # the API won't continue from; that turn's end is set aside too, and the conversation goes on without it.
        end = len(messages)
        while end and _unanswered(messages[end - 1]):
            end -= 1
        if end < len(messages):
            set_aside(self.transcript_path, messages[:end], [_line(message) for message in messages[end:]],
                      "unfinished")
        return messages[:end]

    def recent_conversation(self, count: int) -> list[dict]:
        """The last `count` things the user and this contractor said to each other, as the chat panel shows them
        (display_history: no tool calls, no server context), for another contractor to ask about (a consult).
        Read only: unlike load_messages it never sets a line aside, so a turn in progress, or a line still being
        written, is left exactly as it is."""
        try:
            data = self.transcript_path.read_bytes()
        except FileNotFoundError:
            return []
        messages = []
        for raw in data.splitlines():
            try:
                record = json.loads(raw.decode("utf-8"))
            except ValueError:  # torn, or still being written: skipped here, never rewritten
                continue
            if _is_message(record):
                messages.append(record)
        return display_history(messages)[-count:] if count > 0 else []

    def append_messages(self, messages: list[dict]) -> None:
        with self.transcript_path.open("a", encoding="utf-8") as handle:
            for message in messages:
                handle.write(json.dumps(message, ensure_ascii=False) + "\n")

    # Memory: plain lines so the user can inspect and correct it by hand.
    def notes(self) -> list[str]:
        if not self.memory_path.exists():
            return []
        lines = self.memory_path.read_text(encoding="utf-8").splitlines()
        return [line[2:] if line.startswith("- ") else line for line in lines if line.strip()]

    def remember(self, note: str) -> None:
        note = " ".join(note.split())
        with self.memory_path.open("a", encoding="utf-8") as handle:
            handle.write(f"- {note}\n")

    def forget(self, index: int) -> bool:
        notes = self.notes()
        if not 0 <= index < len(notes):
            return False
        del notes[index]
        self.memory_path.write_text("".join(f"- {n}\n" for n in notes), encoding="utf-8")
        return True


# The most of a tool's result the chat panel is sent: enough for its event chip and its details, never a whole mailbox.
EVENT_TEXT = 600
# The server's own notices to the model after a round's tool results (agent.server_note): a text block in the user
# message that carries the results, never shown as something the user said.
SERVER_NOTE = "agora_server_note"


def display_history(messages: list[dict], events: bool = False,
                    inserts: list[tuple[int, dict]] | None = None) -> list[dict]:
    """Reduce API messages to what the panel shows: user text and assistant text. With `events`, also each tool's
    result where it happened, as {"role": "event", "tool", "text", "error"}: the tool's name from the call it answers
    and the result's own text (cut to EVENT_TEXT), so the chat draws what the record says (scripts/ui/chat_format.gd).
    The calls themselves and the server's context are never shown. `inserts` are (index, entry) pairs: each entry
    shown before the message at that index of `messages` (or at the end), such as Genesis' rounds (rounds.py)."""
    shown = []
    names: dict[str, str] = {}
    pending = sorted(inserts or [], key=lambda pair: pair[0])
    for index, message in enumerate(messages):
        while pending and pending[0][0] <= index:
            shown.append(pending.pop(0)[1])
        if message["role"] not in ("user", "assistant"):
            continue  # context the server added, not something either side said
        content = message["content"]
        if isinstance(content, str):
            text = content
        else:
            text = "".join(b.get("text", "") for b in content if isinstance(b, dict) and b.get("type") == "text"
                           and not str(b.get("text", "")).startswith(f"<{SERVER_NOTE}>"))
            for block in content:
                if not isinstance(block, dict):
                    continue
                if block.get("type") == "tool_use":
                    names[str(block.get("id", ""))] = str(block.get("name", ""))
                elif events and block.get("type") == "tool_result":
                    shown.append({"role": "event", "tool": names.get(str(block.get("tool_use_id", "")), ""),
                                  "text": result_text(block.get("content"))[:EVENT_TEXT],
                                  "error": bool(block.get("is_error", False))})
        if text.strip():
            shown.append({"role": message["role"], "text": text})
    shown += [entry for _, entry in pending]
    return shown


def result_text(content) -> str:
    """A tool result's text: a string, or the text blocks of a list."""
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return "".join(b.get("text", "") for b in content if isinstance(b, dict) and b.get("type") == "text")
    return ""
