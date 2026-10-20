"""The Anthropic API key (and, for Cloud speech only, the OpenAI one; below): where the Agora server gets it, and how
it keeps it to itself.

The key comes from ANTHROPIC_API_KEY if that is set, otherwise from the user's keyring (vault.py): on macOS the
Keychain's generic password whose service is "anthropic-api-key", read with
`security find-generic-password -s anthropic-api-key -w`; on Linux the Secret Service item with the attribute
service=anthropic-api-key, read with `secret-tool lookup service anthropic-api-key` (no shell, a time limit). Either way it leaves the server's environment as soon as the server starts, so nothing the server starts (git,
gh, uv, the sandboxed Godot) can inherit it, and the model clients are handed it explicitly (api_key()). It is never
logged, printed, written to a file or sent to the world; logs and messages to the world are redacted in case anything
ever tries. A key with whitespace or control characters in it is refused rather than used: an HTTP library repeats a
header value it can't send in its error message, and that message would reach the log.

Without a key the server still starts, in a "no key" state the world shows along with how to add one.
"""
from __future__ import annotations

import os
import re
import subprocess
from collections.abc import MutableMapping
from dataclasses import dataclass, field
from typing import Callable

from . import vault

ENV = "ANTHROPIC_API_KEY"
SERVICE = "anthropic-api-key"
SECURITY = vault.SECURITY
LOOKUP_TIMEOUT = 30.0
# Printable ASCII without spaces: anything else could not go in a header, and would be echoed by the error.
_VALID = re.compile(r"[\x21-\x7e]{16,1024}")
_LOOKS_LIKE_A_KEY = re.compile(r"sk-ant-[A-Za-z0-9_\-]{6,}")
REDACTED = "[API key]"


class NoApiKey(Exception):
    """A model call was asked of a live server that has no key."""


@dataclass(frozen=True)
class Lookup:
    """What the keyring gave: the key, or why there is none."""
    key: str | None = field(default=None, repr=False)
    problem: str = ""


Runner = Callable[..., subprocess.CompletedProcess]


def add_command(platform: str | None = None) -> str:
    """What the world shows to fix a missing key: it asks for the key itself, so the key never lands in shell
    history."""
    return vault.store_command(SERVICE, label="Anthropic API key", replace=True, platform=platform)


def keychain_lookup(service: str = SERVICE, *, timeout: float = LOOKUP_TIMEOUT, run: Runner = subprocess.run,
                    platform: str | None = None) -> Lookup:
    """The key from the user's keyring, asked of its tool directly (no shell), with a time limit. Only what the
    tool prints on stdout is the key; its error text never is, so that is what a problem quotes."""
    place = vault.name(platform)
    if not vault.supported(platform) and run is subprocess.run:
        return Lookup(problem="there is no keyring the Hyprtown server knows on this system")
    argv = vault.lookup_argv(service, platform=platform)
    environ = None
    if session := vault.session_env(platform=platform):
        environ = {"PATH": "/usr/bin:/bin", **{k: os.environ[k] for k in ("HOME", "USER") if k in os.environ},
                   **session}
    try:
        result = run(argv, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=timeout, check=False,
                     env=environ)
    except subprocess.TimeoutExpired:
        return Lookup(problem=f"the {place} didn't answer within {timeout:g} seconds")
    except OSError as error:
        return Lookup(problem=f"the {place} couldn't be asked ({error.strerror or error})")
    if vault.not_found(result.returncode, result.stderr or "", platform):
        return Lookup(problem=f"there is no {place} item named {service}")
    if result.returncode != 0:
        tool = os.path.basename(argv[0])
        said = next((line.strip() for line in (result.stderr or "").splitlines() if line.strip()), "")
        said = said.removeprefix(f"{tool}: ")[:160]
        return Lookup(problem=f"the {place} didn't give it ({said or f'{tool} exited with {result.returncode}'})")
    key = (result.stdout or "").strip()
    return Lookup(key=key) if key else Lookup(problem=f"the {place} item {service} is empty")


class KeyState:
    """The server's key as the world may know it: whether there is one and where it came from. The key itself is
    only handed to model clients; it is not in repr() or public()."""

    __slots__ = ("state", "source", "detail", "_key")

    def __init__(self, state: str, source: str = "", detail: str = "", key: str | None = None) -> None:
        self.state = state  # "ok", "missing" or "not_needed" (the offline test model)
        self.source = source  # "environment" or "keychain" when ok
        self.detail = detail
        self._key = key

    def __repr__(self) -> str:
        return f"KeyState({self.state!r}, source={self.source!r})"

    @property
    def present(self) -> bool:
        return self._key is not None

    def public(self) -> dict:
        return {"state": self.state, "source": self.source, "detail": self.detail, "service": SERVICE,
                "place": vault.name(), "add_command": add_command()}


_current: KeyState | None = None


def _checked(raw: str, source: str, where: str) -> KeyState:
    key = raw.strip()
    if not _VALID.fullmatch(key):
        return KeyState("missing", detail=f"No usable API key: {where} doesn't look like one (it has spaces or other "
                                          "characters a key can't contain), so it isn't used.")
    said = f"the {vault.name()}" if source == "keychain" else ENV
    return KeyState("ok", source, f"The API key comes from {said}.", key)


def load(*, fake: bool, environ: MutableMapping[str, str] = os.environ,
         lookup: Callable[[], Lookup] = keychain_lookup) -> KeyState:
    """Once, as the server starts. Takes the key out of the environment whatever happens next, then keeps it here.
    The offline test model needs none, so it never asks the Keychain."""
    global _current
    raw = environ.pop(ENV, None)
    take_speech_key(environ)  # the OpenAI key for Cloud speech leaves the environment too
    if fake:
        _current = KeyState("not_needed", detail="The offline test model needs no API key.")
    elif raw is not None and raw.strip():
        _current = _checked(raw, "environment", ENV)
    else:
        found = lookup()
        if found.key:
            _current = _checked(found.key, "keychain", f"the {vault.name()} item {SERVICE}")
        else:
            _current = KeyState("missing", detail=f"No API key: {found.problem or 'none was found'}, and {ENV} "
                                                  "isn't set.")
    return _current


def current() -> KeyState | None:
    return _current


def api_key() -> str | None:
    """For the model clients. Before load() (tests, tools) it is whatever the environment holds, as the SDK would read."""
    if _current is not None:
        return _current._key
    return os.environ.get(ENV)


def missing_text() -> str:
    """What a model request gets from a server without a key."""
    detail = _current.detail if _current else "No API key."
    return (f"The Hyprtown server has no Anthropic API key, so contractors can't answer. {detail} Add the key to your "
            f"{vault.name()} (About shows how), then restart the Hyprtown server.")


def redact(text: str, shaped: bool = True) -> str:
    """The text with the key taken out, and with `shaped` (for logs) anything shaped like an Anthropic key too. What
    goes to the world loses only the key itself, so a reviewed diff is never altered."""
    key = _current._key if _current else None
    if key and key in text:
        text = text.replace(key, REDACTED)
    if _speech.key and _speech.key in text:
        text = text.replace(_speech.key, REDACTED)
    return _SPEECH_SHAPE.sub(REDACTED, _LOOKS_LIKE_A_KEY.sub(REDACTED, text)) if shaped else text


def reset() -> None:
    """Forget the loaded key (tests)."""
    global _current
    _current = None
    reset_speech()


# ---- the OpenAI key, for Cloud speech only (DECISIONS 125) --------------------------------------------------------------
#
# Voice speaks and hears on this computer unless the owner chooses Cloud (voice/cloud.py). For that, the owner's OpenAI
# API key: OPENAI_API_KEY if the server was started with it, else the keyring item openai-api-key, looked up the first
# time Cloud is used (never at start, so a server that never uses Cloud never asks the keyring). Like the Anthropic key
# it leaves the environment as the server starts (load() calls take_speech_key() first), so nothing the server starts
# inherits it; it is handed only to the cloud speech requests, never logged or sent to the world (redact()), and a
# value with whitespace or control characters is refused.

SPEECH_ENV = "OPENAI_API_KEY"
SPEECH_SERVICE = "openai-api-key"
_SPEECH_SHAPE = re.compile(r"sk-(?:proj-|svcacct-|admin-)?[A-Za-z0-9_\-]{20,}")


class _SpeechKey:
    __slots__ = ("key", "looked", "problem", "source")

    def __init__(self) -> None:
        self.key: str | None = None
        self.looked = False
        self.problem = ""
        self.source = ""

    def __repr__(self) -> str:
        return f"_SpeechKey(looked={self.looked!r}, source={self.source!r})"


_speech = _SpeechKey()


def take_speech_key(environ: MutableMapping[str, str] = os.environ) -> None:
    """At start: OPENAI_API_KEY leaves the environment, kept here if it looks like a key."""
    raw = environ.pop(SPEECH_ENV, None)
    if raw is not None and raw.strip():
        _speech.looked = True
        if _VALID.fullmatch(raw.strip()):
            _speech.key, _speech.source, _speech.problem = raw.strip(), "environment", ""
        else:
            _speech.key, _speech.problem = None, f"{SPEECH_ENV} doesn't look like a key, so it isn't used"


def speech_key(lookup: Callable[[], Lookup] | None = None) -> str | None:
    """The OpenAI key for Cloud speech, looking in the keyring the first time (call it off the event loop)."""
    if not _speech.looked:
        found = (lookup or (lambda: keychain_lookup(SPEECH_SERVICE)))()
        _speech.looked = True
        if found.key and _VALID.fullmatch(found.key.strip()):
            _speech.key, _speech.source, _speech.problem = found.key.strip(), "keychain", ""
        elif found.key:
            _speech.problem = f"the {vault.name()} item {SPEECH_SERVICE} doesn't look like a key, so it isn't used"
        else:
            _speech.problem = found.problem or "none was found"
    return _speech.key


def speech_key_state() -> dict:
    """Whether Cloud speech has a key ("ok", "unknown": not looked for yet, or "missing"), never the key."""
    add = vault.store_command(SPEECH_SERVICE, label="OpenAI API key", replace=True)
    if _speech.key:
        return {"state": "ok", "source": _speech.source, "detail": "Cloud speech has an OpenAI API key.",
                "add_command": add}
    if not _speech.looked:
        return {"state": "unknown", "source": "", "detail": "Cloud speech will look for an OpenAI API key.",
                "add_command": add}
    return {"state": "missing", "source": "",
            "detail": f"Cloud speech has no OpenAI API key: {_speech.problem}. Add it to your {vault.name()} with "
                      f"`{add}`, then choose Cloud again.", "add_command": add}


def forget_speech_lookup() -> None:
    """Look in the keyring again next time (the user chose Cloud again after adding the key)."""
    if _speech.source != "environment" and not _speech.key:
        _speech.looked = False


def reset_speech() -> None:
    global _speech
    _speech = _SpeechKey()
