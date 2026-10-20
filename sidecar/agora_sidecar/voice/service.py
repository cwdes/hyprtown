"""Voice in the Agora server (DECISIONS 97): push-to-talk heard, addressed and answered aloud.

The world records while the push-to-talk key (or the chat's mic button) is held and streams the audio here; on
release this transcribes it, works out who it was said to (address.py) and answers the world with the words and the
addressee, a "heard" message. That is all: this module holds no model client and never starts a conversation turn.
The world shows the words, lets the user cancel or edit them for a moment, and only then sends them as an ordinary
`say` to the contractor that was addressed. Speech addressed to nobody is shown and discarded, so nothing reaches a
model unless it was said to someone.

After a turn the user spoke, the server hands the reply here: a short summary of it (speech.py: never code, emails or
long documents) is spoken in the contractor's own voice (voices.py, dsp.py) and streamed back as audio, sentence by
sentence, to the world that asked.

What is kept: nothing of the audio. A recording lives in memory from its first chunk to its transcription and is
then dropped; synthesized speech is sent and dropped. The words become a normal chat message only when the world
sends them.

client -> server   {"type": "voice", "action": ...}
    "status"                                    the voice snapshot, below
    "warm", "engine"?                           load the models now (Voice turned on): the first words are quicker
    "start", "id", "rate"                       a recording begins (16-bit mono PCM at `rate` Hz follows)
    "chunk", "id", "data"                       base64 of the next PCM bytes
    "cancel", "id"                              drop the recording, unheard
    "end", "id", "panel"?, "facing"?, "engine"? transcribe it; `panel` is the contractor whose chat is open, `facing`
                                                the one the world finds in front of the player within a few metres
    "stop", "request_id"                        stop speaking that reply (the rest is not synthesized)
    "narrate", "request_id", "contractor_id", "text", "engine"?
                                                read the world's own words aloud in that contractor's voice (a
                                                find's or a council line, fixed templates filled from records):
                                                no model runs; answered like a reply (voice_reply, voice_audio)
server -> client
    {"type": "voice", "local": {"stt", "tts"}, "cloud": {"stt", "tts"}, "models", "fetch"}   each {"ready", "detail"}
    {"type": "heard", "id", "text", "to", "how", "ms", "seconds", "engine", "state", "error"?}
                                                `state` is "words", "no_words" (sound but no speech found) or
                                                "silent" (no sound: not transcribed)
                                                `to` is a contractor id or null (nobody: show it, then discard it)
    {"type": "voice_reply", "request_id", "contractor_id", "text", "volume", "error"?}   the words about to be spoken
                                                ("" when there is nothing to say: no audio follows)
    {"type": "voice_audio", "request_id", "contractor_id", "seq", "last", "rate", "data", "ms"}
                                                16-bit mono PCM (base64), one sentence or two per message; `ms` is
                                                how long after the reply ended this audio was ready
"""
from __future__ import annotations

import asyncio
import base64
import logging
import re
import time
from dataclasses import dataclass, field

import numpy as np

from .. import credentials
from . import dsp, engines, models, voices
from .address import names_of, resolve
from .speech import plain_words, spoken

log = logging.getLogger("agora")

# A recording is cut at this length (the world stops there too), and one shorter than MIN_SECONDS is not transcribed.
MAX_SECONDS = 60.0
MIN_SECONDS = 0.25
# A recording quieter than this RMS (full scale 1.0, about -54 dBFS) holds no sound at all: a muted or still-switching
# microphone. It is not transcribed (Whisper would only invent or find nothing).
SILENT_RMS = 0.002
RATES = range(8000, 96001)
# Sentences are synthesized in pieces of about this many characters: the first is heard sooner.
PIECE_CHARS = 140
# A narration the world asks to hear (action "narrate") is at most this long.
NARRATE_CHARS = 1200
ENGINES = ("local", "cloud")


@dataclass
class Recording:
    rate: int
    parts: list[bytes] = field(default_factory=list)
    size: int = 0
    cut: bool = False


class Voice:
    def __init__(self, charter, send, stt=None, tts=None, cloud=None) -> None:
        self.charter = charter
        self.send = send
        cloud = cloud or engines.CloudUnavailable()
        self.stt = {"local": stt or engines.LocalWhisper(), "cloud": cloud}
        self.tts = {"local": tts or engines.LocalKokoro(), "cloud": cloud}
        self.recordings: dict[tuple[int, str], Recording] = {}
        self.stopped: set[str] = set()
        self.tasks: set[asyncio.Task] = set()
        # The council (council.py, DECISIONS 189), set by the server: which other speakers may be read aloud ("council.
        # <member>", in their own voices from data/voices.json), and the words that make speech Genesis' while a council
        # sits ("council", each member's name), so "Nietzsche, …" reaches it through Genesis.
        self.speakers = None
        self.extra_names = None
        # Who hears words said to nobody where the world says the owner stands (`place`, e.g. "council_hall"), or ""
        # (council.Council.hears_in, DECISIONS 196): Genesis in the council hall while no session sits, so "can the
        # council deliberate on …" said aloud there reaches the convening path.
        self.room_listener = None

    def snapshot(self) -> dict:
        return {"type": "voice",
                "local": {"stt": self.stt["local"].status(), "tts": self.tts["local"].status()},
                "cloud": {"stt": self.stt["cloud"].status(), "tts": self.tts["cloud"].status()},
                "models": str(models.models_dir()), "fetch": models.FETCH_COMMAND}

    @staticmethod
    def engine(message: dict) -> str:
        chosen = str(message.get("engine", "local"))
        return chosen if chosen in ENGINES else "local"

    def _spawn(self, coro) -> None:
        task = asyncio.get_running_loop().create_task(coro)
        self.tasks.add(task)
        task.add_done_callback(self.tasks.discard)

    async def handle(self, ws, message: dict) -> None:
        action = message.get("action")
        key = (id(ws), str(message.get("id", "")))
        if action == "status":
            await self.send(ws, self.snapshot())
        elif action == "warm":
            self._spawn(self.warm(ws, self.engine(message)))
        elif action == "start":
            rate = message.get("rate")
            if not isinstance(rate, int) or rate not in RATES:
                await self.send(ws, {"type": "heard", "id": key[1], "text": "", "to": None, "how": "",
                                     "error": "unsupported sample rate"})
                return
            # One recording per world at a time: a new one replaces any left open.
            for other in [k for k in self.recordings if k[0] == key[0]]:
                del self.recordings[other]
            self.recordings[key] = Recording(rate)
        elif action == "chunk":
            recording = self.recordings.get(key)
            data = message.get("data")
            if recording is None or not isinstance(data, str):
                return
            try:
                chunk = base64.b64decode(data, validate=True)
            except ValueError:
                return
            if recording.size + len(chunk) > MAX_SECONDS * recording.rate * 2:
                recording.cut = True
                return
            recording.parts.append(chunk)
            recording.size += len(chunk)
        elif action == "cancel":
            self.recordings.pop(key, None)
        elif action == "end":
            recording = self.recordings.pop(key, None)
            if recording is not None:
                self._spawn(self.hear(ws, key[1], recording, message))
        elif action == "stop":
            self.stopped.add(str(message.get("request_id", "")))
        elif action == "narrate":
            # The world reads one of its own record-made objects aloud in an agent's voice (Home's since-you-left
            # table: Genesis' fixed lines filled from the digest). No model runs; only words the user asked to hear,
            # from a world that is connected, in the voice of a contractor that exists.
            contractor_id = str(message.get("contractor_id", ""))
            text = message.get("text")
            if not self.may_narrate(contractor_id) or not isinstance(text, str) or not text.strip() \
                    or len(text) > NARRATE_CHARS:
                await self.send(ws, {"type": "voice_reply", "request_id": str(message.get("request_id", "")),
                                     "contractor_id": contractor_id, "text": "", "volume": 1.0,
                                     "error": "Nothing to read aloud."})
                return
            # A council member's piece of a speech is read whole (the world sends it a few sentences at a time, as its
            # subtitles), not summarized as a chat reply is.
            self._spawn(self.speak(ws, contractor_id, str(message.get("request_id", "")), text,
                                   self.engine(message), whole=contractor_id.startswith("council.")))
        else:
            await self.send(ws, {"type": "error", "message": f"unknown voice action {action!r}"})

    async def warm(self, ws, engine: str) -> None:
        if engine == "cloud":
            credentials.forget_speech_lookup()  # Cloud chosen (again): look for a key added since
        for part in (self.stt[engine], self.tts[engine]):
            if part.status().get("ready"):
                try:
                    await asyncio.to_thread(part.warm)
                except Exception:
                    log.exception("loading a voice model failed")
        await self.send(ws, self.snapshot())

    def names(self) -> dict[str, list[str]]:
        names = names_of(self.charter.contractors.values())
        extra = self.extra_names() if callable(self.extra_names) else []
        if extra and "genesis" in names:
            names["genesis"] = sorted({*names["genesis"], *extra}, key=len, reverse=True)
        return names

    def may_narrate(self, speaker_id: str) -> bool:
        return speaker_id in self.charter.contractors or (callable(self.speakers) and bool(self.speakers(speaker_id)))

    async def hear(self, ws, utterance: str, recording: Recording, message: dict) -> None:
        engine = self.engine(message)
        heard = {"type": "heard", "id": utterance, "text": "", "to": None, "how": "", "engine": engine}
        pcm = b"".join(recording.parts)
        recording.parts.clear()  # the audio is not kept
        audio = np.frombuffer(pcm[:len(pcm) // 2 * 2], dtype="<i2").astype(np.float32) / 32768.0
        del pcm
        seconds = audio.size / recording.rate
        heard["seconds"] = round(seconds, 2)
        rms = float(np.sqrt(np.mean(np.square(audio)))) if audio.size else 0.0
        peak = float(np.max(np.abs(audio))) if audio.size else 0.0
        levels = f"level {db(rms):.0f} dBFS rms, {db(peak):.0f} peak, mic {mic_name(message)}"
        stt = self.stt[engine]
        state = stt.status()
        if not state.get("ready"):
            await self.send(ws, {**heard, "error": state.get("detail", "Speech to text isn't available.")})
            return
        if seconds < MIN_SECONDS:
            await self.send(ws, {**heard, "error": "Too short to hear."})
            return
        if rms < SILENT_RMS:
            log.info("voice: heard %.1f s of silence (%s), not transcribed; %s", seconds, engine, levels)
            await self.send(ws, {**heard, "state": "silent"})
            return
        names = self.names()
        hint = ", ".join(sorted({c.name for c in self.charter.contractors.values()})) + "."
        started = time.monotonic()
        try:
            text = await asyncio.to_thread(stt.transcribe, engines.resample(audio, recording.rate, engines.STT_RATE),
                                           hint)
        except Exception as error:
            log.exception("speech to text failed")
            await self.send(ws, {**heard, "error": f"Couldn't transcribe that: {error}"})
            return
        finally:
            del audio
        heard["ms"] = int((time.monotonic() - started) * 1000)
        text = re.sub(r"\s+", " ", text).strip()
        place = str(message.get("place", "") or "")
        room = self.room_listener(place) if place and callable(self.room_listener) else ""
        to = resolve(text, names, str(message.get("panel", "") or ""), str(message.get("facing", "") or ""), room)
        heard.update(text=text, to=to.to, how=to.how, state="words" if text else "no_words")
        if recording.cut:
            heard["cut"] = True
        log.info("voice: heard %.1f s in %d ms (%s), %s, addressed to %s; %s", seconds, heard["ms"], engine,
                 "words" if text else "sound but no words", to.to or "nobody", levels)
        await self.send(ws, heard)

    async def speak(self, ws, contractor_id: str, request_id: str, reply: str, engine: str = "local",
                    whole: bool = False) -> None:
        """Speaks the summary of `reply` (`whole`: all of its plain prose) in `contractor_id`'s voice to the world `ws`,
        sentence by sentence."""
        ended = time.monotonic()
        words = plain_words(reply) if whole else spoken(reply)
        profile = voices.profile(contractor_id)
        shown = {"type": "voice_reply", "request_id": request_id, "contractor_id": contractor_id, "text": words,
                 "volume": float(profile.get("volume", 1.0))}
        if not words:
            await self.send(ws, shown)  # nothing to say: the world stops waiting for speech
            return
        tts = self.tts[engine if engine in ENGINES else "local"]
        state = tts.status()
        if not state.get("ready"):
            await self.send(ws, {**shown, "error": state.get("detail", "Text to speech isn't available.")})
            return
        await self.send(ws, shown)
        pieces = split(words)
        for seq, piece in enumerate(pieces):
            if request_id in self.stopped:
                break
            try:
                samples, rate = await asyncio.to_thread(render, tts, piece, profile)
            except Exception as error:
                log.exception("text to speech failed")
                await self.send(ws, {**shown, "error": f"Couldn't speak that: {error}"})
                return
            pcm = (np.clip(samples, -1.0, 1.0) * 32767).astype("<i2").tobytes()
            await self.send(ws, {"type": "voice_audio", "request_id": request_id, "contractor_id": contractor_id,
                                 "seq": seq, "last": seq == len(pieces) - 1, "rate": rate,
                                 "data": base64.b64encode(pcm).decode("ascii"),
                                 "ms": int((time.monotonic() - ended) * 1000)})
            if seq == 0:
                log.info("voice: first audio for %s %d ms after the reply ended", contractor_id,
                         int((time.monotonic() - ended) * 1000))
        self.stopped.discard(request_id)


def db(level: float) -> float:
    return 20 * np.log10(max(level, 1e-6))


def mic_name(message: dict) -> str:
    """The device name the world says it recorded with, for the log only: printable, short."""
    mic = message.get("mic")
    name = mic.get("device") if isinstance(mic, dict) else None
    return "".join(c for c in str(name or "unknown") if c.isprintable())[:60]


def render(tts, text: str, profile: dict) -> tuple[np.ndarray, int]:
    """One piece in a voice: the base voice (local or cloud), then the agent's treatment."""
    samples, rate = tts.synthesize(text, profile)
    return dsp.treat(samples, rate, profile.get("treatment")), rate


def split(words: str) -> list[str]:
    """Sentences, joined while short, so each piece is about PIECE_CHARS."""
    sentences = [s for s in re.split(r"(?<=[.!?])\s+", words.strip()) if s]
    pieces: list[str] = []
    for sentence in sentences:
        if pieces and len(pieces[-1]) + len(sentence) < PIECE_CHARS and len(pieces) > 0 and len(pieces[-1]) < 40:
            pieces[-1] += " " + sentence
        else:
            pieces.append(sentence)
    return pieces
