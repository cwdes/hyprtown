"""Telegram, for the phone relay (relay.py): the Bot API over HTTPS, with long polling, so nothing on the Mac listens.

The bot token is the only credential here, and it is handled like one:
- It is read from the user's keyring (vault.py: on macOS the Keychain's generic password with service
  agora-telegram-bot, read by `security`; on Linux the Secret Service item service=agora-telegram-bot, read by
  `secret-tool`), when the relay first needs it, and then kept only in this process's memory. It is never logged, written to a file, put in an
  environment variable or passed to another process, so nothing the sandbox runs can inherit it.
- The Bot API puts the token in every request's path, so requests go through urllib, which logs nothing. (The HTTP
  library the Anthropic SDK uses logs every request's URL at INFO, which would print the token into the server's log.)
  Errors carry Telegram's own description or the network's reason, with the token scrubbed out, never the URL.
- Requests go only to https://api.telegram.org (tests point at a dead address on this Mac instead), with time limits
  and no redirects.

The transport is injectable. Tests and --fake use FakeTelegram, which answers from memory and never touches the
network or the Keychain.
"""
from __future__ import annotations

import asyncio
import json
import logging
import re
import secrets
import ssl
import subprocess
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Callable

from . import vault

API_ROOT = "https://api.telegram.org"
# Tests may point the real transport at a dead address on this Mac; nothing else is ever reached.
_LOCAL_ROOT = re.compile(r"http://127\.0\.0\.1:\d{1,5}")
KEYCHAIN_SERVICE = "agora-telegram-bot"
SECURITY = vault.SECURITY
# What @BotFather hands out: the bot's number, a colon and a secret.
TOKEN = re.compile(r"\d{3,15}:[A-Za-z0-9_-]{30,80}")
_METHOD = re.compile(r"[A-Za-z]{3,40}")
# A long poll's HTTP read limit is its wait plus this: the request ends itself (and its connection closes) before the
# relay gives the poll up (relay.STALLED_AFTER is longer), so the next poll never meets a still-open one (409).
LONG_POLL_GRACE = 5.0
MAX_ANSWER = 4 * 1024 * 1024
MAX_PHOTO = 10 * 1024 * 1024  # Telegram's limit for photos sent by upload
log = logging.getLogger("agora")


class TelegramError(Exception):
    """A request that failed: Telegram's own description (or the network's reason), never the URL or the token.
    `code` is Telegram's error code (401 a refused token, 403 a chat that blocked the bot, 409 another reader of
    this bot's updates, 429 slow down for `retry_after` seconds); 0 when Telegram wasn't reached."""

    def __init__(self, description: str, code: int = 0, retry_after: float = 0.0):
        super().__init__(description)
        self.code = code
        self.retry_after = retry_after


# ---- the token ------------------------------------------------------------------------------------------------------

def store_command(platform: str | None = None) -> str:
    """What the user runs in a terminal to keep the bot token in their keyring. It asks for the token."""
    return vault.store_command(KEYCHAIN_SERVICE, "agora", label="Hyprtown Telegram bot", platform=platform)


def keychain_token(run: Callable[..., subprocess.CompletedProcess] = subprocess.run,
                   platform: str | None = None) -> str | None:
    """The bot token from the user's keyring, or None if there is none (or it isn't shaped like a token).

    The keyring's tool runs with nothing of this process's environment but PATH (and, on Linux, the session bus
    that reaches the keyring), and its answer stays in memory. The caller keeps it out of logs, files and other
    processes."""
    try:
        # A minute: macOS may first ask whether `security` may use the item, Linux to unlock the keyring.
        result = run(vault.lookup_argv(KEYCHAIN_SERVICE, platform=platform), capture_output=True, text=True,
                     timeout=60, env={"PATH": "/usr/bin:/bin", **vault.session_env(platform=platform)},
                     stdin=subprocess.DEVNULL)
    except (OSError, subprocess.TimeoutExpired):
        return None
    if result.returncode != 0:
        return None
    token = (result.stdout or "").strip()
    return token if TOKEN.fullmatch(token) else None


# ---- the real transport -----------------------------------------------------------------------------------------------

def _tls() -> ssl.SSLContext:
    """Certificates checked against macOS's own trust store (truststore comes with the Anthropic SDK); Python's
    default store where it is missing."""
    try:
        import truststore

        return truststore.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    except Exception:
        return ssl.create_default_context()


class _NoRedirects(urllib.request.HTTPRedirectHandler):
    """The Bot API never redirects; a request that would follow one somewhere else fails instead."""

    def redirect_request(self, *args, **kwargs):
        return None


async def in_thread(function: Callable, *args):
    """A blocking call in a daemon thread: a long poll in flight never holds up the server's exit (the default
    executor's threads are waited for when the loop closes)."""
    loop = asyncio.get_running_loop()
    future = loop.create_future()

    def settle(result, error) -> None:
        if future.done():
            return
        if error is not None:
            future.set_exception(error)
        else:
            future.set_result(result)

    def work() -> None:
        try:
            result, error = function(*args), None
        except BaseException as caught:  # handed back to the awaiting coroutine
            result, error = None, caught
        try:
            loop.call_soon_threadsafe(settle, result, error)
        except RuntimeError:
            pass  # the loop closed while this was in flight

    threading.Thread(target=work, name="telegram", daemon=True).start()
    return await future


def _multipart(fields: dict, photo: bytes) -> tuple[bytes, str]:
    boundary = "agora" + secrets.token_hex(12)
    parts = []
    for key, value in fields.items():
        text = value if isinstance(value, str) else json.dumps(value)
        parts.append(f'--{boundary}\r\nContent-Disposition: form-data; name="{key}"\r\n\r\n{text}\r\n'.encode())
    parts.append(f'--{boundary}\r\nContent-Disposition: form-data; name="photo"; filename="after.jpg"\r\n'
                 "Content-Type: image/jpeg\r\n\r\n".encode())
    parts += [photo, f"\r\n--{boundary}--\r\n".encode()]
    return b"".join(parts), f"multipart/form-data; boundary={boundary}"


class UrlTransport:
    """The Bot API through urllib: one POST per call, in a daemon thread, with a time limit."""

    def __init__(self, token: str, root: str = API_ROOT):
        if not isinstance(token, str) or not TOKEN.fullmatch(token):
            raise ValueError("That isn't a Telegram bot token.")
        if root != API_ROOT and not _LOCAL_ROOT.fullmatch(root):
            raise ValueError(f"Telegram is reached only at {API_ROOT}.")
        self._token = token
        self.root = root
        self._opener = urllib.request.build_opener(_NoRedirects, urllib.request.HTTPSHandler(context=_tls()))

    def __repr__(self) -> str:
        return f"UrlTransport({self.root}, token hidden)"

    def scrub(self, text: str) -> str:
        return str(text).replace(self._token, "‹token›")

    async def call(self, method: str, params: dict | None = None, *, photo: Path | None = None,
                   timeout: float = 15.0):
        return await in_thread(self._request, method, dict(params or {}), photo, timeout)

    def _request(self, method: str, params: dict, photo: Path | None, timeout: float):
        if not _METHOD.fullmatch(method):
            raise ValueError("not a Bot API method")
        if photo is None:
            body, content_type = json.dumps(params).encode("utf-8"), "application/json"
        else:
            data = photo.read_bytes()
            if len(data) > MAX_PHOTO:
                raise TelegramError("The picture is too large to send.")
            body, content_type = _multipart(params, data)
        request = urllib.request.Request(f"{self.root}/bot{self._token}/{method}", data=body, method="POST",
                                         headers={"Content-Type": content_type})
        try:
            with self._opener.open(request, timeout=timeout) as response:
                raw = response.read(MAX_ANSWER)
        except urllib.error.HTTPError as error:
            raise self._refused(error) from None
        except (urllib.error.URLError, OSError, ValueError) as error:  # includes time limits
            reason = getattr(error, "reason", None) or error
            raise TelegramError(self.scrub(f"Telegram couldn't be reached ({reason})")) from None
        try:
            answer = json.loads(raw)
        except ValueError:
            raise TelegramError("Telegram's answer couldn't be read.") from None
        if not isinstance(answer, dict) or not answer.get("ok"):
            raise TelegramError(self.scrub(str((answer or {}).get("description") or "Telegram refused the request")))
        return answer.get("result")

    def _refused(self, error: urllib.error.HTTPError) -> TelegramError:
        try:
            answer = json.loads(error.read(MAX_ANSWER))
        except Exception:
            answer = {}
        answer = answer if isinstance(answer, dict) else {}
        parameters = answer.get("parameters") if isinstance(answer.get("parameters"), dict) else {}
        retry = parameters.get("retry_after")
        description = answer.get("description") or f"Telegram answered HTTP {error.code}"
        return TelegramError(self.scrub(str(description))[:300], int(answer.get("error_code") or error.code),
                             float(retry) if isinstance(retry, (int, float)) else 0.0)


# ---- a stand-in -----------------------------------------------------------------------------------------------------------

class FakeTelegram:
    """Telegram for tests and the offline test model: answers from memory, never the network or the Keychain.

    `calls` records every call as (method, params, photo). Tests put updates in with push() (a /pair message, a button
    press) and can make a method fail with fail(). With `demo` (--fake), the made-up phone sends back a pairing code
    shown in the world a moment later, so the whole flow can be seen offline, and what it receives is written to the
    server's log. It never presses a button."""

    username = "agora_offline_test_bot"
    PHONE = {"id": 700001, "is_bot": False, "first_name": "Offline test phone"}

    def __init__(self, demo: bool = False, delay: float = 3.0):
        self.demo = demo
        self.delay = delay
        self.calls: list[tuple[str, dict, Path | None]] = []
        self.queue: list[dict] = []
        self.failures: dict[str, TelegramError] = {}
        self.next_update = 1
        self.next_message = 100
        self._arrived: asyncio.Event | None = None

    def __repr__(self) -> str:
        return "FakeTelegram()"

    def push(self, update: dict) -> dict:
        update = {"update_id": self.next_update, **update}
        self.next_update += 1
        self.queue.append(update)
        if self._arrived is not None:
            self._arrived.set()
        return update

    def fail(self, method: str, error: TelegramError | None) -> None:
        if error is None:
            self.failures.pop(method, None)
        else:
            self.failures[method] = error

    def sent(self, method: str) -> list[dict]:
        return [params for name, params, _ in self.calls if name == method]

    def pairing_started(self, code: str) -> None:
        """--fake: the made-up phone answers the code shown in the world, as the user would from Telegram."""
        if not self.demo:
            return
        phone = self.PHONE

        def answer() -> None:
            self.push({"message": {"message_id": 1, "from": phone, "chat": {**phone, "type": "private"},
                                   "date": int(time.time()), "text": f"/pair {code}"}})

        asyncio.get_running_loop().call_later(self.delay, answer)

    async def call(self, method: str, params: dict | None = None, *, photo: Path | None = None,
                   timeout: float = 15.0):
        params = dict(params or {})
        if method != "getUpdates":
            self.calls.append((method, params, photo))
        await asyncio.sleep(0)
        if method in self.failures:
            raise self.failures[method]
        if method == "getMe":
            return {"id": 4242, "is_bot": True, "first_name": "Hyprtown (offline test)", "username": self.username}
        if method == "getUpdates":
            return await self._updates(int(params.get("offset", 0)), float(params.get("timeout", 0)))
        if method in ("sendMessage", "sendPhoto"):
            if self.demo:
                shown = re.sub(r"<[^>]+>", "", str(params.get("text") or params.get("caption") or ""))
                log.info("offline test phone received %s: %s", "a picture" if photo else "a message",
                         " / ".join(line for line in shown.splitlines() if line.strip()))
            self.next_message += 1
            return {"message_id": self.next_message, "chat": {"id": params.get("chat_id")}, "date": 0}
        if method == "editMessageText":
            return {"message_id": params.get("message_id"), "chat": {"id": params.get("chat_id")}}
        if method == "answerCallbackQuery":
            return True
        raise TelegramError(f"Not Found: method {method}", 404)

    async def _updates(self, offset: int, wait: float) -> list[dict]:
        self.queue = [update for update in self.queue if update["update_id"] >= offset]
        if not self.queue and wait > 0:
            self._arrived = self._arrived or asyncio.Event()
            self._arrived.clear()
            try:
                await asyncio.wait_for(self._arrived.wait(), wait)
            except asyncio.TimeoutError:
                pass
        return list(self.queue)


# ---- the calls the relay makes --------------------------------------------------------------------------------------------

class Bot:
    """The few Bot API calls the relay needs, over any transport."""

    def __init__(self, transport):
        self.transport = transport

    async def me(self) -> dict:
        result = await self.transport.call("getMe", {}, timeout=15)
        return result if isinstance(result, dict) else {}

    async def updates(self, offset: int, wait: float) -> list[dict]:
        result = await self.transport.call("getUpdates", {
            "offset": offset, "timeout": int(wait), "allowed_updates": ["message", "callback_query"]},
            timeout=wait + LONG_POLL_GRACE)
        return [update for update in result if isinstance(update, dict)] if isinstance(result, list) else []

    async def send(self, chat_id: int, text: str, keyboard: list[list[dict]] | None = None, *,
                   silent: bool = False) -> int:
        """`silent`: the phone shows it without a sound or a buzz (disable_notification)."""
        params = {"chat_id": chat_id, "text": text, "parse_mode": "HTML", "link_preview_options": {"is_disabled": True}}
        if keyboard:
            params["reply_markup"] = {"inline_keyboard": keyboard}
        if silent:
            params["disable_notification"] = True
        result = await self.transport.call("sendMessage", params)
        return int(result.get("message_id", 0)) if isinstance(result, dict) else 0

    async def edit(self, chat_id: int, message_id: int, text: str, keyboard: list[list[dict]] | None = None) -> None:
        """Replaces a message's text; without a keyboard its buttons go."""
        params = {"chat_id": chat_id, "message_id": message_id, "text": text, "parse_mode": "HTML",
                  "link_preview_options": {"is_disabled": True}}
        if keyboard:
            params["reply_markup"] = {"inline_keyboard": keyboard}
        try:
            await self.transport.call("editMessageText", params)
        except TelegramError as error:
            if "not modified" not in str(error):  # the same text again is no failure
                raise

    async def answer(self, callback_id: str, text: str = "", alert: bool = False) -> None:
        """The reply to a press: a note that passes, or with `alert` a pop-up the user dismisses."""
        params = {"callback_query_id": callback_id, "text": text[:190]}
        if alert:
            params["show_alert"] = True
        await self.transport.call("answerCallbackQuery", params)

    async def photo(self, chat_id: int, path: Path, caption: str) -> int:
        result = await self.transport.call("sendPhoto", {"chat_id": chat_id, "caption": caption[:1000]}, photo=path,
                                           timeout=60)
        return int(result.get("message_id", 0)) if isinstance(result, dict) else 0

    def pairing_started(self, code: str) -> None:
        hook = getattr(self.transport, "pairing_started", None)
        if hook:
            hook(code)
