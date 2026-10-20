"""Voice (DECISIONS 97): what is spoken, who hears, the voices' treatment and the protocol, with fake engines.

Nothing here needs a microphone or the downloaded models; the one test that uses the real models skips without them.
"""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import base64
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")

import numpy as np
from websockets.asyncio.client import connect
from websockets.asyncio.server import serve

from agora_sidecar.charter import Charter
from agora_sidecar.server import Sidecar
from agora_sidecar.store import ContractorStore
from agora_sidecar.voice import address, dsp, engines, models, speech, voices
from agora_sidecar.voice.service import split


def fresh_home() -> None:
    os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")


CODE_MARKERS = ("```", "def ", "import ", "return ", "{", "}", "=>", "();", "self.", "#!/")
MAIL_MARKERS = ("From:", "Subject:", "To:", "@", "wrote:", "Original Message", ">")


class SpokenSummaryTests(unittest.TestCase):
    def assert_clean(self, said: str):
        for marker in CODE_MARKERS + MAIL_MARKERS:
            self.assertNotIn(marker, said, f"{marker!r} would be read aloud: {said!r}")
        self.assertLessEqual(len(said), speech.MAX_CHARS + len(speech.REST_IN_CHAT) + 2)

    def test_conversation_is_spoken_as_it_is(self):
        self.assertEqual(speech.spoken("Hi! Everything is quiet in Hyprtown."), "Hi! Everything is quiet in Hyprtown.")
        self.assertEqual(speech.spoken(""), "")

    def test_code_is_never_read(self):
        reply = ("Here's the fix.\n\n```python\ndef add(a, b):\n    return a + b\n```\n\nIt adds the two numbers. "
                 "Call `add(1, 2)` from `scripts/tools/main.py`.")
        said = speech.spoken(reply)
        self.assert_clean(said)
        self.assertTrue(said.startswith("Here's the fix."))
        self.assertTrue(said.endswith(speech.REST_IN_CHAT))
        self.assertNotIn("main.py", said)

    def test_an_unclosed_fence_hides_everything_after_it(self):
        said = speech.spoken("Started it.\n```gdscript\nfunc _ready():\n    pass")
        self.assert_clean(said)
        self.assertEqual(said, "Started it. " + speech.REST_IN_CHAT)

    def test_plain_inline_words_are_kept(self):
        self.assertEqual(speech.spoken("Open the `Approvals` page."), "Open the Approvals page.")

    def test_emails_are_never_read(self):
        reply = ("You have one important message, from your bank about a payment.\n\n"
                 "From: Alerts <alerts@bank.example>\nSubject: Payment due\nDate: Tue, 6 Oct 2026\n\n"
                 "> Dear customer, your payment of $120 is due on Friday.\n> Regards, the bank\n\n"
                 "-----Original Message-----\nFrom: someone@example.com\nThe whole thread follows here.")
        said = speech.spoken(reply)
        self.assert_clean(said)
        self.assertIn("one important message", said)
        self.assertNotIn("Dear customer", said)
        self.assertNotIn("thread follows", said)

    def test_tool_results_and_the_test_model_mark_are_not_read(self):
        said = speech.spoken("[offline test model] Genesis heard: remember milk [tool: Noted in memory: milk]")
        self.assertEqual(said, "Genesis heard: remember milk. " + speech.REST_IN_CHAT)

    def test_long_replies_are_cut_to_a_few_sentences(self):
        reply = " ".join(f"This is sentence number {i} of a long document about the harbour." for i in range(40))
        said = speech.spoken(reply)
        self.assert_clean(said)
        self.assertLessEqual(said.count("sentence number"), speech.MAX_SENTENCES)
        self.assertTrue(said.endswith(speech.REST_IN_CHAT))

    def test_one_endless_sentence_is_cut_at_a_word(self):
        said = speech.spoken("word " * 200)
        self.assert_clean(said)
        self.assertTrue(said.endswith(speech.REST_IN_CHAT))

    def test_markdown_lists_tables_and_links_read_as_words(self):
        reply = ("## Today\n\n- **Builder** finished the deck\n- Mail is quiet\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n"
                 "See [the run](https://example.com/run/1) or https://example.com.")
        said = speech.spoken(reply)
        self.assert_clean(said)
        self.assertIn("Builder finished the deck.", said)
        self.assertNotIn("http", said)
        self.assertNotIn("|", said)

    def test_a_reply_that_is_only_code_says_where_it_is(self):
        self.assertEqual(speech.spoken("```\nprint(1)\n```"), speech.ONLY_IN_CHAT)


class Named:
    def __init__(self, cid, name):
        self.id, self.name = cid, name


NAMES = address.names_of([Named("genesis", "Genesis"), Named("builder", "Builder"),
                          Named("correspondent", "Mailman"), Named("lab", "Analyst")])


class AddressingTests(unittest.TestCase):
    def test_a_name_first_or_last_addresses_that_contractor(self):
        for text, who in (("Genesis, what's new?", "genesis"), ("Hey Builder, is the deck done?", "builder"),
                          ("mailman anything important today", "correspondent"),
                          ("Is the deck done, Builder?", "builder"), ("Okay, the Mailman. Any letters?", "correspondent"),
                          ("Correspondent, check my mail.", "correspondent")):
            self.assertEqual(address.resolve(text, NAMES, panel="genesis", facing="lab"),
                             address.Addressed(who, "named"), text)

    def test_a_name_in_the_middle_is_talk_about_it(self):
        self.assertEqual(address.resolve("Could you ask Builder to fix the deck?", NAMES),
                         address.Addressed(None, ""))
        self.assertEqual(address.resolve("Could you ask Builder to fix the deck?", NAMES, facing="genesis"),
                         address.Addressed("genesis", "facing"))

    def test_the_open_panel_comes_before_who_you_face(self):
        self.assertEqual(address.resolve("what's new", NAMES, panel="builder", facing="genesis"),
                         address.Addressed("builder", "panel"))
        self.assertEqual(address.resolve("what's new", NAMES, facing="genesis"), address.Addressed("genesis", "facing"))

    def test_nobody_and_strangers(self):
        self.assertEqual(address.resolve("what's new", NAMES), address.Addressed(None, ""))
        self.assertEqual(address.resolve("what's new", NAMES, panel="nobody", facing="ghost"),
                         address.Addressed(None, ""))
        self.assertEqual(address.resolve("   ", NAMES, panel="genesis"), address.Addressed(None, ""))
        self.assertEqual(address.resolve("Genesisaurus, hello", NAMES), address.Addressed(None, ""))


SR = 24000


def tone(seconds=1.5, glide=0.25):
    t = np.arange(int(SR * seconds)) / SR
    f0 = 130 * 2 ** (glide * np.sin(2 * np.pi * 1.5 * t))
    phase = 2 * np.pi * np.cumsum(f0) / SR
    return sum(np.sin(k * phase) / k for k in range(1, 30)) * 0.2


def spread(x):
    f0, _ = dsp.track_pitch(np.asarray(x, dtype=np.float64), SR)
    cents = 1200 * np.log2(f0[f0 > 0] / 130.0)
    return float(np.percentile(cents, 90) - np.percentile(cents, 10)), float(np.median(cents))


class TreatmentTests(unittest.TestCase):
    def test_every_voice_in_the_table_treats_cleanly(self):
        x = tone()
        for who in list(voices.table()["agents"]) + ["someone-created"]:
            y = dsp.treat(x, SR, voices.profile(who)["treatment"])
            self.assertEqual(y.shape, x.shape, who)
            self.assertTrue(np.isfinite(y).all(), who)
            self.assertLessEqual(float(np.max(np.abs(y))), 0.9, who)
            self.assertGreater(float(np.max(np.abs(y))), 0.5, who)

    def test_flatten_draws_the_pitch_toward_its_median_and_keeps_it(self):
        before, centre = spread(tone())
        half, half_centre = spread(dsp.repitch(tone(), SR, flatten=0.5))
        flat, flat_centre = spread(dsp.repitch(tone(), SR, flatten=1.0))
        self.assertAlmostEqual(half / before, 0.5, delta=0.12)
        self.assertLess(flat, 30)
        for moved in (half_centre, flat_centre):
            self.assertAlmostEqual(moved, centre, delta=30)

    def test_pitch_moves_by_its_ratio(self):
        _, centre = spread(tone())
        _, up = spread(dsp.repitch(tone(), SR, ratio=1.25))
        self.assertAlmostEqual(up - centre, 1200 * np.log2(1.25), delta=40)

    def test_quantize_pulls_onto_semitones(self):
        f0 = np.array([0, 131.0, 140.0, 150.0, 0])
        pulled = dsp.target_pitch(f0, 1.0, 0.0, 1.0)
        cents = 1200 * np.log2(pulled[1:4] / 440.0)
        np.testing.assert_allclose(cents, np.round(cents / 100) * 100, atol=1e-6)
        self.assertEqual((pulled[0], pulled[4]), (0, 0))

    def test_formants_move_and_the_pitch_stays(self):
        x = tone()

        def centroid(sig):
            spectrum = np.abs(np.fft.rfft(sig))
            freqs = np.fft.rfftfreq(sig.size, 1 / SR)
            return float(np.sum(freqs * spectrum) / np.sum(spectrum))

        up = dsp.warp_formants(x, SR, 1.2)
        self.assertGreater(centroid(up), centroid(x) * 1.05)
        self.assertAlmostEqual(spread(up)[1], spread(x)[1], delta=25)

    def test_no_treatment_is_the_voice_itself(self):
        x = tone()
        np.testing.assert_allclose(dsp.treat(x, SR, {}), x.astype(np.float32), atol=1e-6)
        y = dsp.treat(x, SR, {"flatten": 0.0, "formant": 1.0})
        np.testing.assert_allclose(y / np.max(np.abs(y)), x / np.max(np.abs(x)), atol=1e-4)


class VoiceTableTests(unittest.TestCase):
    def test_every_seed_contractor_has_its_own_voice(self):
        charter = Charter()
        table = voices.table()
        base = {cid: table["agents"][cid]["voice"] for cid in charter.contractors}
        self.assertEqual(len(set(base.values())), len(base), "each agent sounds different")
        for cid in base:
            self.assertTrue(voices.profile(cid)["treatment"], cid)

    def test_a_created_contractor_always_gets_the_same_voice(self):
        first = voices.profile("coach-7")
        self.assertEqual(first, voices.profile("coach-7"))
        self.assertIn(first["voice"], voices.table()["created"]["pool"])

    def test_resample(self):
        x = np.sin(2 * np.pi * 440 * np.arange(48000) / 48000).astype(np.float32)
        y = engines.resample(x, 48000, 16000)
        self.assertEqual(y.size, 16000)
        spectrum = np.abs(np.fft.rfft(y))
        self.assertAlmostEqual(float(np.argmax(spectrum)) * 16000 / y.size, 440, delta=2)

    def test_pieces(self):
        self.assertEqual(split("Hi. I looked at Hyprtown and everything is quiet for now. Builder is idle."),
                         ["Hi. I looked at Hyprtown and everything is quiet for now.", "Builder is idle."])


def pcm(seconds=1.0, rate=48000) -> str:
    samples = (0.2 * np.sin(2 * np.pi * 200 * np.arange(int(rate * seconds)) / rate) * 32767).astype("<i2")
    return base64.b64encode(samples.tobytes()).decode()


class VoiceProtocolTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        fresh_home()
        self.sidecar = Sidecar("secret", fake=True)
        self.stt = engines.FakeSTT("Genesis, what's new?")
        self.tts = engines.FakeTTS()
        self.sidecar.voice.stt["local"] = self.stt
        self.sidecar.voice.tts["local"] = self.tts
        self.turns = []
        real_turn = self.sidecar.agent.turn

        async def counted(contractor, store, text, emit, channel="world"):
            self.turns.append((contractor.id, text, channel))
            return await real_turn(contractor, store, text, emit, channel=channel)

        self.sidecar.agent.turn = counted
        self.server = await serve(self.sidecar.handle, "127.0.0.1", 0)
        self.url = f"ws://127.0.0.1:{self.server.sockets[0].getsockname()[1]}"

    async def asyncTearDown(self):
        self.server.close()
        await self.server.wait_closed()

    async def recv_until(self, ws, kind):
        while True:
            message = json.loads(await asyncio.wait_for(ws.recv(), timeout=5))
            if message["type"] == kind:
                return message

    async def join(self, ws):
        await ws.send(json.dumps({"type": "auth", "token": "secret"}))
        return await self.recv_until(ws, "voice")

    async def talk(self, ws, uid="u1", seconds=1.0, **end):
        await ws.send(json.dumps({"type": "voice", "action": "start", "id": uid, "rate": 48000}))
        await ws.send(json.dumps({"type": "voice", "action": "chunk", "id": uid, "data": pcm(seconds)}))
        await ws.send(json.dumps({"type": "voice", "action": "end", "id": uid, **end}))
        return await self.recv_until(ws, "heard")

    def transcripts(self):
        return {cid: ContractorStore(cid).load_messages() for cid in self.sidecar.charter.contractors}

    async def test_the_greeting_says_what_voice_can_do(self):
        async with connect(self.url) as ws:
            state = await self.join(ws)
            self.assertTrue(state["local"]["stt"]["ready"])
            self.assertFalse(state["cloud"]["stt"]["ready"])
            self.assertIn("owner's review", state["cloud"]["stt"]["detail"])

    async def test_named_speech_is_heard_and_addressed_but_never_sent_by_the_server(self):
        async with connect(self.url) as ws:
            await self.join(ws)
            heard = await self.talk(ws, facing="builder")
            self.assertEqual((heard["text"], heard["to"], heard["how"]), ("Genesis, what's new?", "genesis", "named"))
            await asyncio.sleep(0.1)
            self.assertEqual(self.turns, [], "hearing never starts a turn; the world sends the words")
            self.assertTrue(all(not messages for messages in self.transcripts().values()))

    async def test_silence_and_sound_without_words_are_told_apart(self):
        silent = base64.b64encode(np.zeros(48000, dtype="<i2").tobytes()).decode()
        self.stt.heard = ""
        async with connect(self.url) as ws:
            await self.join(ws)
            await ws.send(json.dumps({"type": "voice", "action": "start", "id": "q", "rate": 48000}))
            await ws.send(json.dumps({"type": "voice", "action": "chunk", "id": "q", "data": silent}))
            await ws.send(json.dumps({"type": "voice", "action": "end", "id": "q", "mic": {"device": "bluez_input.X"}}))
            quiet = await self.recv_until(ws, "heard")
            self.assertEqual((quiet["state"], quiet["text"], quiet["to"]), ("silent", "", None))
            self.assertEqual(self.stt.calls, 0, "silence is not transcribed")
            noisy = await self.talk(ws, "n")
            self.assertEqual((noisy["state"], noisy["text"], noisy["to"]), ("no_words", "", None))

    async def test_unaddressed_speech_never_reaches_a_model(self):
        self.stt.heard = "what a lovely evening"
        async with connect(self.url) as ws:
            await self.join(ws)
            heard = await self.talk(ws)
            self.assertEqual((heard["text"], heard["to"]), ("what a lovely evening", None))
            await asyncio.sleep(0.1)
        self.assertEqual(self.turns, [])
        self.assertTrue(all(not messages for messages in self.transcripts().values()))

    async def test_panel_and_facing_come_from_the_world_and_are_checked(self):
        self.stt.heard = "how is it going"
        async with connect(self.url) as ws:
            await self.join(ws)
            self.assertEqual((await self.talk(ws, panel="correspondent", facing="builder"))["to"], "correspondent")
            self.assertEqual((await self.talk(ws, "u2", facing="builder"))["to"], "builder")
            self.assertIsNone((await self.talk(ws, "u3", panel="intruder", facing="../../etc"))["to"])

    async def test_said_to_nobody_in_the_council_hall_it_convenes_the_council_through_genesis(self):
        words = "Can the council deliberate on ways to keep a small project healthy?"
        self.stt.heard = words
        async with connect(self.url) as ws:
            await self.join(ws)
            self.assertIsNone((await self.talk(ws, place="lodge"))["to"], "elsewhere, still nobody")
            heard = await self.talk(ws, "u2", place="council_hall")
            self.assertEqual((heard["to"], heard["how"]), ("genesis", "room"))
            await ws.send(json.dumps({"type": "say", "contractor_id": "genesis", "text": words, "request_id": "r1",
                                      "voice": True}))
            await self.recv_until(ws, "done")
        live = self.sidecar.council.live
        self.assertEqual((live["question"], live["asked"]["words"], live["asked"]["via"]),
                         ("ways to keep a small project healthy", words, "voice"))
        await self.sidecar.council.tasks[live["id"]]

    async def test_cancel_and_too_short_are_not_transcribed(self):
        async with connect(self.url) as ws:
            await self.join(ws)
            await ws.send(json.dumps({"type": "voice", "action": "start", "id": "c", "rate": 48000}))
            await ws.send(json.dumps({"type": "voice", "action": "chunk", "id": "c", "data": pcm(1.0)}))
            await ws.send(json.dumps({"type": "voice", "action": "cancel", "id": "c"}))
            await ws.send(json.dumps({"type": "voice", "action": "end", "id": "c"}))
            short = await self.talk(ws, "s", seconds=0.1)
            self.assertEqual((short["id"], short["text"], short["to"]), ("s", "", None))
            self.assertIn("short", short["error"])
        self.assertEqual(self.stt.calls, 0)
        self.assertEqual(self.sidecar.voice.recordings, {}, "no audio is kept")

    async def test_cloud_is_not_used_until_its_key_handling_is_merged(self):
        async with connect(self.url) as ws:
            await self.join(ws)
            heard = await self.talk(ws, engine="cloud")
            self.assertIsNone(heard["to"])
            self.assertEqual(heard["error"], engines.CLOUD_PENDING)
        self.assertEqual(self.stt.calls, 0)

    async def test_without_models_it_says_how_to_fetch_them(self):
        self.sidecar.voice.stt["local"] = engines.LocalWhisper()
        with mock.patch.dict(os.environ, {"AGORA_VOICE_MODELS": tempfile.mkdtemp()}):
            async with connect(self.url) as ws:
                state = await self.join(ws)
                self.assertFalse(state["local"]["stt"]["ready"])
                heard = await self.talk(ws)
                self.assertIn(models.FETCH_COMMAND, heard["error"])

    async def test_a_spoken_turn_is_answered_aloud_with_a_summary(self):
        async with connect(self.url) as ws:
            await self.join(ws)
            await ws.send(json.dumps({"type": "say", "contractor_id": "genesis", "text": "remember the boat",
                                      "request_id": "r1", "voice": True, "speak": True}))
            done = await self.recv_until(ws, "done")
            self.assertEqual(done["request_id"], "r1")
            reply = await self.recv_until(ws, "voice_reply")
            self.assertEqual((reply["request_id"], reply["contractor_id"]), ("r1", "genesis"))
            self.assertNotIn("[tool", reply["text"])
            self.assertNotIn("offline test model", reply["text"])
            chunks = [await self.recv_until(ws, "voice_audio")]
            while not chunks[-1]["last"]:
                chunks.append(await self.recv_until(ws, "voice_audio"))
            self.assertEqual([c["seq"] for c in chunks], list(range(len(chunks))))
            self.assertEqual(chunks[0]["rate"], 24000)
            self.assertGreater(len(base64.b64decode(chunks[0]["data"])), 1000)
            self.assertEqual(" ".join(self.tts.spoken), reply["text"])
        self.assertEqual(self.turns, [("genesis", "remember the boat", "voice")])
        # The words are an ordinary chat message.
        self.assertEqual(ContractorStore("genesis").load_messages()[0]["content"], "remember the boat")

    async def test_the_world_can_have_its_own_lines_read_aloud_without_a_model(self):
        lines = "While you were away, Builder finished “Lamps on the jetty”. One approval is waiting."
        async with connect(self.url) as ws:
            await self.join(ws)
            await ws.send(json.dumps({"type": "voice", "action": "narrate", "request_id": "n1",
                                      "contractor_id": "genesis", "text": lines}))
            reply = await self.recv_until(ws, "voice_reply")
            self.assertEqual((reply["request_id"], reply["contractor_id"]), ("n1", "genesis"))
            chunk = await self.recv_until(ws, "voice_audio")
            self.assertEqual(chunk["request_id"], "n1")
            # Nobody that isn't a contractor, nothing empty, nothing long.
            for bad in ({"contractor_id": "intruder", "text": lines}, {"contractor_id": "genesis", "text": " "},
                        {"contractor_id": "genesis", "text": "x" * 5000}):
                await ws.send(json.dumps({"type": "voice", "action": "narrate", "request_id": "bad", **bad}))
                refused = await self.recv_until(ws, "voice_reply")
                self.assertEqual((refused["request_id"], refused["text"]), ("bad", ""))
                self.assertIn("error", refused)
        self.assertEqual(self.turns, [], "reading the world's own words aloud never starts a turn")
        self.assertTrue(all(not messages for messages in self.transcripts().values()))

    async def test_typed_turns_are_not_spoken(self):
        async with connect(self.url) as ws:
            await self.join(ws)
            await ws.send(json.dumps({"type": "say", "contractor_id": "builder", "text": "hello",
                                      "request_id": "r2", "speak": True}))
            await self.recv_until(ws, "done")
            await asyncio.sleep(0.1)
        self.assertEqual(self.tts.spoken, [])
        self.assertEqual(self.turns, [("builder", "hello", "world")])


@unittest.skipUnless(models.present(models.STT_MODEL) and models.present(models.TTS_MODEL)
                     and engines.LocalWhisper().status()["ready"] and engines.LocalKokoro().status()["ready"],
                     "the voice models aren't downloaded (python3 tools/fetch_voice.py)")
class RealModelsTest(unittest.TestCase):
    def test_a_treated_voice_is_understood(self):
        tts, stt = engines.LocalKokoro(), engines.LocalWhisper()
        from agora_sidecar.voice.service import render
        samples, rate = render(tts, "Genesis, the harbour is quiet tonight.", voices.profile("genesis"))
        heard = stt.transcribe(engines.resample(samples, rate, engines.STT_RATE), "Genesis.").lower()
        for word in ("genesis", "harbour", "quiet", "tonight"):
            self.assertIn(word, heard.replace("harbor", "harbour"))


if __name__ == "__main__":
    unittest.main()
