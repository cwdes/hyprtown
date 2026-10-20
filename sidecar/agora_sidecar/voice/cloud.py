"""Cloud speech (DECISIONS 97, 98): OpenAI hears and speaks, behind the same interface as the local engines.

Used only when the owner chooses Cloud in the "?" sheet: then, and only then, a recording goes to OpenAI's
transcription API and the words to be spoken to its speech API. The key is the owner's OpenAI API key, held by
credentials.py (`speech_key()`: OPENAI_API_KEY at start, else the keyring item openai-api-key, looked up the first time
Cloud is used); it is handed to the request here as a header and to nothing else. Errors are reported without it.
"""
from __future__ import annotations

import io
import wave

import httpx
import numpy as np

from .. import credentials

API = "https://api.openai.com/v1"
STT_MODEL = "gpt-4o-mini-transcribe"
TTS_MODEL = "gpt-4o-mini-tts"
TTS_RATE = 24000  # the speech API's "pcm": 24 kHz, 16-bit, mono
TIMEOUT = 30.0
# How the cloud voice is asked to read; the agent's treatment (dsp.py) is applied after, as for the local voices.
STYLE = "Speak clearly and evenly, calm and precise, like a courteous android."


def wav(audio: np.ndarray, rate: int) -> bytes:
    out = io.BytesIO()
    with wave.open(out, "wb") as file:
        file.setnchannels(1)
        file.setsampwidth(2)
        file.setframerate(rate)
        file.writeframes((np.clip(audio, -1, 1) * 32767).astype("<i2").tobytes())
    return out.getvalue()


class CloudOpenAI:
    kind = "cloud"

    def __init__(self, transport: httpx.BaseTransport | None = None) -> None:
        self.transport = transport

    def status(self) -> dict:
        state = credentials.speech_key_state()
        if state["state"] == "missing":
            return {"ready": False, "detail": state["detail"], "add_command": state["add_command"]}
        detail = ("OpenAI, with your key: recordings and replies go to OpenAI's servers."
                  if state["state"] == "ok" else
                  "OpenAI, with your OpenAI API key from the keyring (openai-api-key), checked when you choose Cloud.")
        return {"ready": True, "detail": detail, "loaded": state["state"] == "ok"}

    def warm(self) -> None:
        credentials.speech_key()  # the keyring lookup, once (a worker thread calls this)

    def _post(self, path: str, **kwargs) -> httpx.Response:
        key = credentials.speech_key()
        if not key:
            raise RuntimeError(credentials.speech_key_state()["detail"])
        with httpx.Client(base_url=API, timeout=TIMEOUT, transport=self.transport,
                          headers={"Authorization": f"Bearer {key}"}) as client:
            try:
                response = client.post(path, **kwargs)
            except httpx.HTTPError as error:
                raise RuntimeError(credentials.redact(f"OpenAI couldn't be reached ({type(error).__name__})")) from None
        if response.status_code != 200:
            try:
                said = str(response.json().get("error", {}).get("message", ""))[:200]
            except ValueError:
                said = ""
            raise RuntimeError(credentials.redact(f"OpenAI said {response.status_code}" + (f": {said}" if said else "")))
        return response

    def transcribe(self, audio: np.ndarray, hint: str = "") -> str:
        response = self._post("/audio/transcriptions", files={"file": ("speech.wav", wav(audio, 16000), "audio/wav")},
                              data={"model": STT_MODEL, "language": "en", "prompt": hint})
        return str(response.json().get("text", "")).strip()

    def synthesize(self, text: str, profile: dict) -> tuple[np.ndarray, int]:
        response = self._post("/audio/speech", json={"model": TTS_MODEL, "voice": profile.get("cloud_voice", "alloy"),
                                                     "input": text, "response_format": "pcm", "instructions": STYLE})
        pcm = response.content[:len(response.content) // 2 * 2]
        return np.frombuffer(pcm, dtype="<i2").astype(np.float32) / 32768.0, TTS_RATE
