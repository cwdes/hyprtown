"""Speech to text and text to speech behind one small interface each, local or cloud (DECISIONS 97).

Local is the default and works offline: faster-whisper (Whisper small.en, int8 on the CPU) hears, Kokoro-82M (ONNX on
the CPU) speaks. The models come from tools/fetch_voice.py; their Python packages are the sidecar's dependencies but
are imported only when first used, so the server starts as fast as before and runs without them.

Cloud is an engine behind the same interface. It needs an API key, and reading a key is enforcement code that only
the owner merges (DECISIONS 68), so until that change is in, Cloud reports itself unavailable and nothing is sent
anywhere: `CloudUnavailable` below.

Every engine method here is blocking and runs off the event loop (service.py runs them in a worker thread, one
at a time per engine).
"""
from __future__ import annotations

import threading
from typing import Protocol

import numpy as np

from . import models

STT_RATE = 16000
CLOUD_PENDING = ("Cloud speech isn't available yet: reading its API key changes the server's key handling, which "
                 "waits for the owner's review. Local speech works offline meanwhile.")


class SpeechToText(Protocol):
    kind: str

    def status(self) -> dict: ...                       # {"ready": bool, "detail": str}
    def warm(self) -> None: ...                         # load the model now (the first words are then quick)
    def transcribe(self, audio: np.ndarray, hint: str = "") -> str: ...   # float32 mono at STT_RATE


class TextToSpeech(Protocol):
    kind: str

    def status(self) -> dict: ...
    def warm(self) -> None: ...
    def synthesize(self, text: str, profile: dict) -> tuple[np.ndarray, int]: ...   # float32 mono, its rate


def _importable(module: str) -> bool:
    import importlib.util
    try:
        return importlib.util.find_spec(module) is not None
    except (ImportError, ValueError):
        return False


class LocalWhisper:
    kind = "local"

    def __init__(self, threads: int = 8, beam: int = 5) -> None:
        self.threads = threads
        self.beam = beam
        self._model = None
        self._lock = threading.Lock()

    def status(self) -> dict:
        if not _importable("faster_whisper"):
            return {"ready": False, "detail": "faster-whisper isn't installed: uv sync --project sidecar"}
        if not models.present(models.STT_MODEL):
            return {"ready": False, "detail": models.missing_text("speech-to-text (" + models.STT_MODEL + ")")}
        return {"ready": True, "detail": "Whisper small.en on this computer", "loaded": self._model is not None}

    def warm(self) -> None:
        with self._lock:
            if self._model is None:
                from faster_whisper import WhisperModel
                self._model = WhisperModel(str(models.folder(models.STT_MODEL)), device="cpu",
                                           compute_type="int8", cpu_threads=self.threads)

    def transcribe(self, audio: np.ndarray, hint: str = "") -> str:
        self.warm()
        with self._lock:
            segments, _info = self._model.transcribe(
                audio, language="en", beam_size=self.beam, vad_filter=True, condition_on_previous_text=False,
                initial_prompt=hint or None)
            words = []
            for segment in segments:
                # Whisper fills silence and noise with stock phrases ("Thank you."): drop what it doubts was speech.
                if segment.no_speech_prob > 0.6 and segment.avg_logprob < -0.8:
                    continue
                words.append(segment.text.strip())
        return " ".join(w for w in words if w).strip()


class LocalKokoro:
    kind = "local"

    def __init__(self) -> None:
        self._engine = None
        self._lock = threading.Lock()

    def status(self) -> dict:
        if not _importable("kokoro_onnx"):
            return {"ready": False, "detail": "kokoro-onnx isn't installed: uv sync --project sidecar"}
        if not models.present(models.TTS_MODEL):
            return {"ready": False, "detail": models.missing_text("voice (" + models.TTS_MODEL + ")")}
        return {"ready": True, "detail": "Kokoro voices on this computer", "loaded": self._engine is not None}

    def warm(self) -> None:
        with self._lock:
            if self._engine is None:
                from kokoro_onnx import Kokoro
                folder = models.folder(models.TTS_MODEL)
                self._engine = Kokoro(str(folder / "kokoro-v1.0.onnx"), str(folder / "voices-v1.0.bin"))

    def synthesize(self, text: str, profile: dict) -> tuple[np.ndarray, int]:
        self.warm()
        with self._lock:
            voice = profile.get("voice", "am_michael")
            mix = profile.get("mix")
            if isinstance(mix, dict) and mix:
                total = sum(float(w) for w in mix.values()) or 1.0
                voice = sum(self._engine.get_voice_style(name) * (float(w) / total) for name, w in mix.items())
            samples, rate = self._engine.create(text, voice=voice, speed=float(profile.get("speed", 1.0)),
                                                lang=str(profile.get("lang", "en-us")))
        return np.asarray(samples, dtype=np.float32), int(rate)


class CloudUnavailable:
    """Cloud speech before its key handling is merged: never ready, never sends anything."""
    kind = "cloud"

    def status(self) -> dict:
        return {"ready": False, "detail": CLOUD_PENDING}

    def warm(self) -> None:
        pass

    def transcribe(self, audio: np.ndarray, hint: str = "") -> str:
        raise RuntimeError(CLOUD_PENDING)

    def synthesize(self, text: str, profile: dict) -> tuple[np.ndarray, int]:
        raise RuntimeError(CLOUD_PENDING)


class FakeSTT:
    """For tests: hears whatever `heard` says (a fixed text, or a function of the audio)."""
    kind = "local"

    def __init__(self, heard="hello there") -> None:
        self.heard = heard
        self.calls = 0

    def status(self) -> dict:
        return {"ready": True, "detail": "test transcriber"}

    def warm(self) -> None:
        pass

    def transcribe(self, audio: np.ndarray, hint: str = "") -> str:
        self.calls += 1
        return self.heard(audio) if callable(self.heard) else str(self.heard)


class FakeTTS:
    """For tests: a quiet tone a twentieth of a second per word."""
    kind = "local"

    def __init__(self) -> None:
        self.spoken: list[str] = []

    def status(self) -> dict:
        return {"ready": True, "detail": "test voice"}

    def warm(self) -> None:
        pass

    def synthesize(self, text: str, profile: dict) -> tuple[np.ndarray, int]:
        self.spoken.append(text)
        rate = 24000
        n = int(rate * 0.05 * max(1, len(text.split())))
        return (0.1 * np.sin(2 * np.pi * 220 * np.arange(n) / rate)).astype(np.float32), rate


def resample(audio: np.ndarray, rate: int, target: int) -> np.ndarray:
    """Linear resampling after a gentle low-pass when going down (speech recognition needs no more)."""
    audio = np.asarray(audio, dtype=np.float32)
    if rate == target or audio.size == 0:
        return audio
    if target < rate:
        # A short moving average as the anti-alias filter: enough for Whisper's 16 kHz.
        width = max(1, int(round(rate / target)))
        if width > 1:
            audio = np.convolve(audio, np.ones(width, dtype=np.float32) / width, mode="same")
    positions = np.arange(0, audio.size, rate / target, dtype=np.float64)
    return np.interp(positions, np.arange(audio.size), audio).astype(np.float32)
