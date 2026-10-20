"""Where the user's secrets live: the macOS login Keychain, or on Linux the desktop keyring (the Secret Service, as
GNOME Keyring or KWallet provide it). Only the user puts a secret there, from a terminal, with a command that asks
for it, so it never lands in shell history, a file or a chat; the Agora server only reads it.

This module only knows the two tools and what they say: `security` on macOS and `secret-tool` (libsecret) on Linux.
Each caller runs the lookup itself, with its own time limit, and keeps the answer to itself (credentials.py,
mail.py, telegram.py). An item is named by a service and, for some, an account; both are attributes on Linux.
"""
from __future__ import annotations

import os
import shlex
import sys
from collections.abc import Mapping

SECURITY = "/usr/bin/security"
SECRET_TOOL = "/usr/bin/secret-tool"
# What reaches the user's keyring on Linux: the session bus it listens on. None of these is a secret.
SESSION = ("DBUS_SESSION_BUS_ADDRESS", "XDG_RUNTIME_DIR")
PLATFORM = sys.platform  # tests stand in the other system here


def _platform(platform: str | None) -> str:
    return PLATFORM if platform is None else platform


def supported(platform: str | None = None) -> bool:
    return _platform(platform) == "darwin" or _platform(platform).startswith("linux")


def name(platform: str | None = None) -> str:
    """What the user calls the place, for messages: "Keychain" on macOS, "keyring" elsewhere."""
    return "Keychain" if _platform(platform) == "darwin" else "keyring"


def tool(platform: str | None = None) -> str:
    return SECURITY if _platform(platform) == "darwin" else SECRET_TOOL


def lookup_argv(service: str, account: str | None = None, platform: str | None = None) -> list[str]:
    """The lookup, as argv for a direct exec (no shell). Its stdout is the secret and nothing else."""
    if _platform(platform) == "darwin":
        return [SECURITY, "find-generic-password", "-s", service, *(["-a", account] if account else []), "-w"]
    return [SECRET_TOOL, "lookup", "service", service, *(["account", account] if account else [])]


def not_found(returncode: int, stderr: str = "", platform: str | None = None) -> bool:
    """Whether the tool said there is no such item, rather than that it couldn't look. `security` says 44
    (errSecItemNotFound); `secret-tool` exits 1 and says nothing, where a keyring it can't reach exits 1 with why."""
    if _platform(platform) == "darwin":
        return returncode == 44
    return returncode == 1 and not (stderr or "").strip()


def store_command(service: str, account: str | None = None, *, label: str, replace: bool = False,
                  platform: str | None = None) -> str:
    """What the user runs in a terminal to store a secret. Both ask for it (`-w` last on macOS), so it never sits in
    the shell's history. `secret-tool store` replaces an item with the same attributes; `security` needs -U."""
    if _platform(platform) == "darwin":
        names = f"-s {service} -a {account}" if account else f'-a "$USER" -s {service}'
        return f"security add-generic-password{' -U' if replace else ''} {names} -w"
    attributes = f"service {service}" + (f" account {account}" if account else "")
    return f"secret-tool store --label={shlex.quote(label)} {attributes}"


def session_env(environ: Mapping[str, str] = os.environ, platform: str | None = None) -> dict[str, str]:
    """What `secret-tool` needs, beyond PATH, to find the user's keyring: the session bus. Nothing on macOS."""
    if _platform(platform) == "darwin":
        return {}
    return {key: environ[key] for key in SESSION if key in environ}
