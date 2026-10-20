"""Cloud speech's key and requests (DECISIONS 125), with a fake OpenAI: nothing here reaches the network or the keyring."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import json
import os
import subprocess
import sys
import tempfile
import unittest

os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")

import httpx
import numpy as np

from agora_sidecar import credentials
from agora_sidecar.voice import cloud, engines
from agora_sidecar.voice.service import Voice

KEY = "sk-proj-" + "A1b2C3d4" * 6


def found(key=KEY):
    calls = []

    def lookup():
        calls.append(1)
        return credentials.Lookup(key=key) if key else credentials.Lookup(problem="there is no keyring item")
    lookup.calls = calls
    return lookup


class SpeechKeyTests(unittest.TestCase):
    def setUp(self):
        credentials.reset()
        self.addCleanup(credentials.reset)

    def test_the_key_leaves_the_environment_at_start_and_no_child_gets_it(self):
        environ = {"OPENAI_API_KEY": KEY, "PATH": os.environ.get("PATH", "")}
        credentials.load(fake=True, environ=environ)
        self.assertNotIn("OPENAI_API_KEY", environ)
        self.assertEqual(credentials.speech_key(found(None)), KEY)
        self.assertEqual(credentials.speech_key_state()["source"], "environment")
        os.environ.pop("OPENAI_API_KEY", None)
        child = subprocess.run([sys.executable, "-c", "import os; print(os.environ.get('OPENAI_API_KEY', ''))"],
                               capture_output=True, text=True, check=True)
        self.assertEqual(child.stdout.strip(), "")

    def test_the_keyring_is_asked_only_when_cloud_is_used_and_once(self):
        credentials.load(fake=True, environ={})
        self.assertEqual(credentials.speech_key_state()["state"], "unknown")
        lookup = found()
        self.assertEqual(credentials.speech_key(lookup), KEY)
        self.assertEqual(credentials.speech_key(lookup), KEY)
        self.assertEqual(len(lookup.calls), 1)
        state = credentials.speech_key_state()
        self.assertEqual((state["state"], state["source"]), ("ok", "keychain"))
        self.assertNotIn(KEY, json.dumps(state))

    def test_missing_and_malformed_keys_say_how_to_add_one(self):
        credentials.speech_key(found(None))
        state = credentials.speech_key_state()
        self.assertEqual(state["state"], "missing")
        self.assertIn("openai-api-key", state["detail"])
        credentials.forget_speech_lookup()
        self.assertEqual(credentials.speech_key_state()["state"], "unknown")
        self.assertIsNone(credentials.speech_key(found("sk has spaces in it, not a key at all")))
        self.assertIn("doesn't look like a key", credentials.speech_key_state()["detail"])

    def test_the_key_is_redacted_from_logs_and_messages(self):
        credentials.speech_key(found())
        self.assertNotIn(KEY, credentials.redact(f"error near {KEY} in a header", shaped=False))
        self.assertNotIn("sk-proj-Zz", credentials.redact("an unknown sk-proj-ZzZzZzZzZzZzZzZzZzZzZzZz", shaped=True))


class FakeOpenAI:
    def __init__(self, status=200):
        self.requests = []
        self.status = status

    def __call__(self, request: httpx.Request) -> httpx.Response:
        self.requests.append(request)
        if self.status != 200:
            return httpx.Response(self.status, json={"error": {"message": f"bad key {KEY}"}})
        if request.url.path.endswith("/audio/transcriptions"):
            return httpx.Response(200, json={"text": " Genesis, what's new? "})
        pcm = (0.2 * np.sin(np.arange(2400) / 4) * 32767).astype("<i2").tobytes()
        return httpx.Response(200, content=pcm)


class CloudEngineTests(unittest.TestCase):
    def setUp(self):
        credentials.reset()
        self.addCleanup(credentials.reset)
        self.api = FakeOpenAI()
        self.engine = cloud.CloudOpenAI(httpx.MockTransport(self.api))

    def test_requests_carry_the_key_only_in_their_header(self):
        credentials.speech_key(found())
        self.assertTrue(self.engine.status()["ready"])
        self.assertEqual(self.engine.transcribe(np.zeros(16000, dtype=np.float32), "Genesis."), "Genesis, what's new?")
        samples, rate = self.engine.synthesize("Hello.", {"cloud_voice": "onyx"})
        self.assertEqual((rate, samples.size), (cloud.TTS_RATE, 2400))
        hear, speak = self.api.requests
        for request in (hear, speak):
            self.assertEqual(request.headers["authorization"], f"Bearer {KEY}")
            self.assertEqual(request.url.host, "api.openai.com")
            self.assertNotIn(KEY, str(request.url))
        self.assertIn(b'name="model"', hear.content)
        body = json.loads(speak.content)
        self.assertEqual((body["voice"], body["response_format"], body["input"]), ("onyx", "pcm", "Hello."))
        self.assertNotIn(KEY, hear.content.decode("latin-1"))

    def test_without_a_key_nothing_is_sent(self):
        credentials.speech_key(found(None))
        self.assertFalse(self.engine.status()["ready"])
        with self.assertRaises(RuntimeError) as raised:
            self.engine.transcribe(np.zeros(16000, dtype=np.float32))
        self.assertIn("secret-tool store" if sys.platform.startswith("linux") else "security", str(raised.exception))
        self.assertEqual(self.api.requests, [])

    def test_errors_never_carry_the_key(self):
        credentials.speech_key(found())
        engine = cloud.CloudOpenAI(httpx.MockTransport(FakeOpenAI(status=401)))
        with self.assertRaises(RuntimeError) as raised:
            engine.synthesize("Hello.", {})
        self.assertIn("401", str(raised.exception))
        self.assertNotIn(KEY, str(raised.exception))


class EngineChoiceTests(unittest.IsolatedAsyncioTestCase):
    async def test_local_speech_never_touches_the_cloud(self):
        credentials.reset()
        self.addCleanup(credentials.reset)
        credentials.speech_key(found())
        api = FakeOpenAI()
        sent = []

        async def send(ws, payload):
            sent.append(payload)

        class Charter:
            contractors = {}

        voice = Voice(Charter(), send, stt=engines.FakeSTT("hello"), tts=engines.FakeTTS(),
                      cloud=cloud.CloudOpenAI(httpx.MockTransport(api)))
        await voice.speak(object(), "genesis", "r", "All quiet here.", "local")
        self.assertEqual(api.requests, [])
        await voice.speak(object(), "genesis", "r2", "All quiet here.", "cloud")
        await asyncio.sleep(0)
        self.assertEqual(len(api.requests), 1)
        self.assertEqual([m["type"] for m in sent], ["voice_reply", "voice_audio", "voice_reply", "voice_audio"])


if __name__ == "__main__":
    unittest.main()
