"""Reports: what a contractor did on its own at "Do and tell me" (the tell level, DECISIONS 140).

When the charter lets a contractor act without asking (Charter.resolve(decided_by="charter")), the act is reported in
plain words written from the record (charter._report), never by a model:

    reports.json   [{"id", "at" (UTC), "contractor_id", "capability", "approval_id", "text", "read"}], oldest first,
                   the newest KEEP kept; a change Builder merged on its own also carries "run_id", "pictures" and
                   "undo" (automerge.py, update())

The world shows them in the Approvals inbox, in "while you were away" (away.py) and in the contractor's own chat
(the history message). Only the runtime writes this file; reading or marking one read changes nothing else.
"""
from __future__ import annotations

import json
import secrets
from datetime import datetime, timezone

from .store import agora_home, write_json

FILE = "reports.json"
KEEP = 200


def _now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def _all() -> list[dict]:
    try:
        data = json.loads((agora_home() / FILE).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return []
    return [item for item in data if isinstance(item, dict) and isinstance(item.get("text"), str)] \
        if isinstance(data, list) else []


def post(contractor_id: str, capability: str, text: str, approval_id: str = "") -> str:
    """Adds a report; returns its id."""
    items = _all()
    report = {"id": "rep_" + secrets.token_hex(4), "at": _now(), "contractor_id": contractor_id,
              "capability": capability, "approval_id": approval_id, "text": text[:600], "read": False}
    items.append(report)
    write_json(agora_home() / FILE, items[-KEEP:])
    return report["id"]


def update(report_id: str, **fields) -> dict | None:
    """What a report says and carries as the act it reports moves on (automerge.py: Builder's change merged on its own
    gets its before-and-after pictures, its run and its Undo; an undo says so). Only the runtime calls this. Keys:
    text, run_id, pictures ([{"view", "before", "after"}], paths inside the run's folder), undo ({"state", "detail"}).
    Returns the report, or None when it is gone."""
    items = _all()
    report = next((item for item in items if item.get("id") == report_id), None)
    if report is None:
        return None
    for key, value in fields.items():
        if key == "text":
            report["text"] = str(value)[:600]
        elif key in ("run_id", "pictures", "undo"):
            report[key] = value
    write_json(agora_home() / FILE, items)
    return report


def get(report_id: str) -> dict | None:
    return next((item for item in _all() if item.get("id") == report_id), None)


def recent(limit: int = 20, contractor_id: str | None = None) -> list[dict]:
    """The newest reports first, optionally only one contractor's."""
    items = [item for item in _all() if contractor_id is None or item.get("contractor_id") == contractor_id]
    return list(reversed(items[-limit:]))


def between(since: datetime, until: datetime) -> list[dict]:
    """Reports posted in (since, until], oldest first (for "while you were away")."""
    out = []
    for item in _all():
        try:
            at = datetime.fromisoformat(str(item.get("at")))
        except ValueError:
            continue
        if at.tzinfo is None:
            at = at.replace(tzinfo=timezone.utc)
        if since < at <= until:
            out.append(item)
    return out


def mark_read(ids: object) -> int:
    """Marks these reports read (the user saw them); returns how many changed."""
    wanted = {str(i) for i in ids} if isinstance(ids, list) else set()
    items = _all()
    changed = 0
    for item in items:
        if item.get("id") in wanted and not item.get("read"):
            item["read"] = True
            changed += 1
    if changed:
        write_json(agora_home() / FILE, items)
    return changed


def snapshot(limit: int = 20) -> dict:
    """The world's "reports" message: the newest reports and how many are unread."""
    items = _all()
    return {"type": "reports", "unread": sum(1 for item in items if not item.get("read")),
            "items": list(reversed(items[-limit:]))}
