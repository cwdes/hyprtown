"""A model per agent (models.py, DECISIONS 141): who resolves to which model for chat and background work, the owner's
choices from About, the request shape per model, and spend priced at each model's own list price. No model runs."""
from __future__ import annotations

import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import json
import os
import tempfile
import unittest
from types import SimpleNamespace
from unittest import mock

from anthropic.types.beta import BetaMessage

from agora_sidecar import agent as agent_module, models, spend
from agora_sidecar.agent import ClaudeAgent
from agora_sidecar.charter import Charter
from agora_sidecar.store import ContractorStore, agora_home


def fresh_home() -> None:
    os.environ["AGORA_HOME"] = tempfile.mkdtemp(prefix="agora-test-")


class Resolution(unittest.TestCase):
    def setUp(self) -> None:
        fresh_home()

    def test_each_agent_resolves_to_the_owners_defaults(self):
        expected = {
            ("builder", "chat"): "claude-sonnet-5-5",
            ("genesis", "chat"): "claude-sonnet-5-5",
            ("correspondent", "chat"): "claude-haiku-5-5",
            ("lab", "chat"): "claude-sonnet-5-5",
            ("some-new-contractor", "chat"): "claude-sonnet-5-5",
        }
        for (agent_id, purpose), model in expected.items():
            self.assertEqual(models.for_agent(agent_id, purpose), model, agent_id)
        for agent_id in ("builder", "genesis", "correspondent", "some-new-contractor"):
            self.assertEqual(models.for_agent(agent_id, "background"), "claude-haiku-5-5", agent_id)
        self.assertEqual(models.for_agent("genesis"), "claude-sonnet-5-5", "chat is the default purpose")
        # Chat effort (2026-10-09): the Mailman low; the Lab and Builder medium; Genesis medium for the owner's
        # conversations (DECISIONS 198, 216).
        self.assertEqual([models.effort_for(a) for a in ("correspondent", "genesis", "lab", "builder")],
                         ["low", "medium", "medium", "medium"])

    def test_claude_code_runs_by_work_for_the_mason_and_by_its_entry_for_a_desk(self):
        self.assertEqual(models.claude_code_model("builder"), "opus")
        self.assertEqual(models.claude_code_model("builder", "docs"), "sonnet")
        self.assertEqual(models.claude_code_model("builder", "docs", failed_before=True), "opus")
        # A desk (the Lab's included) runs on its entry's limits.model, whatever the work (DECISIONS 216).
        self.assertEqual(models.claude_code_model("lab", "docs"), "opus")
        with mock.patch("agora_sidecar.projects.for_agent", return_value={"limits": {"model": "sonnet"}}):
            self.assertEqual((models.claude_code_model("noticer", "code"),
                              models.claude_code_model("noticer", failed_before=True)), ("sonnet", "opus"))
            self.assertEqual((models.for_agent("noticer"), models.effort_for("noticer")), ("claude-opus-5-5", "medium"),
                             "a desk's agent plans its work with the owner on Opus")
        self.assertEqual(models.desk_claude_code(), "opus", "a new desk's entry gets Opus")

    def test_every_default_and_choice_has_a_price(self):
        for choice in models.choices():
            self.assertIn(choice["id"], spend.PRICES)
        self.assertEqual([c["id"] for c in models.choices()],
                         ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"])

    def test_the_owners_choice_wins_and_goes_back_to_the_default(self):
        models.set_model("genesis", "background", "claude-sonnet-5-5")
        self.assertEqual(models.for_agent("genesis", "background"), "claude-sonnet-5-5")
        self.assertEqual(models.for_agent("genesis", "chat"), "claude-sonnet-5-5")
        saved = json.loads((agora_home() / "models.json").read_text(encoding="utf-8"))
        self.assertEqual(saved, {"agents": {"genesis": {"background": "claude-sonnet-5-5"}}})
        models.set_model("genesis", "background", None)
        self.assertEqual(models.for_agent("genesis", "background"), "claude-haiku-5-5")
        self.assertEqual(json.loads((agora_home() / "models.json").read_text(encoding="utf-8")), {"agents": {}})

    def test_only_a_listed_model_and_purpose_can_be_set(self):
        with self.assertRaises(ValueError):
            models.set_model("genesis", "chat", "claude-haiku-4-5-20251001")
        with self.assertRaises(ValueError):
            models.set_model("genesis", "dreaming", "claude-opus-5-5")
        # A hand-edited settings file with an unknown model is ignored, not sent to the API.
        (agora_home() / "models.json").write_text(json.dumps({"agents": {"genesis": {"chat": "gpt-9"}}}))
        self.assertEqual(models.for_agent("genesis"), "claude-sonnet-5-5")

    def test_request_options_leave_out_fallbacks_where_the_model_has_none(self):
        haiku = models.request_options("claude-haiku-5-5")
        self.assertEqual(haiku, {"thinking": models.THINKING, "betas": [models.BINDING_BETA]})
        for model in ("claude-opus-5-5", "claude-sonnet-5-5"):
            options = models.request_options(model)
            self.assertEqual(options["extra_body"], {"fallbacks": "default"})
            self.assertEqual(options["betas"], [models.FALLBACK_BETA, models.BINDING_BETA])
        self.assertEqual(models.quick_options("claude-haiku-5-5")["thinking"], {"type": "disabled"})
        self.assertNotIn("thinking", models.quick_options("claude-sonnet-5-5"))

    def test_the_snapshot_shows_models_defaults_and_prices(self):
        models.set_model("builder", "chat", "claude-opus-5-5")
        shot = models.snapshot([("builder", "Builder"), ("genesis", "Genesis")])
        builder, genesis = shot["agents"]
        self.assertEqual((builder["chat"], builder["chat_default"]), ("claude-opus-5-5", False))
        self.assertEqual((genesis["chat"], genesis["chat_default"], genesis["background_default"]),
                         ("claude-sonnet-5-5", True, True))
        self.assertEqual(shot["prices"]["claude-haiku-5-5"]["input"], 0.10)
        self.assertEqual(shot["prices"]["claude-haiku-5-5"]["long"]["above"], 100_000)


class Prices(unittest.TestCase):
    USAGE = {"input_tokens": 10_000, "output_tokens": 2_000, "cache_read_input_tokens": 50_000,
             "cache_creation_input_tokens": 4_000}

    def test_each_model_is_priced_at_its_own_list_price(self):
        def by_hand(inp, out, read):
            return (10_000 * inp + 2_000 * out + 50_000 * read + 4_000 * inp * 1.25) / 1_000_000
        self.assertAlmostEqual(spend.cost("claude-opus-5-5", self.USAGE), by_hand(4.0, 20.0, 0.20))
        self.assertAlmostEqual(spend.cost("claude-sonnet-5-5", self.USAGE), by_hand(2.0, 10.0, 0.10))
        self.assertAlmostEqual(spend.cost("claude-haiku-5-5", self.USAGE), by_hand(0.10, 0.50, 0.01))
        self.assertAlmostEqual(spend.cost("claude-haiku-4-5-20251001", self.USAGE), by_hand(1.0, 5.0, 0.10))

    def test_a_long_haiku_prompt_pays_the_long_prices(self):
        long = {"input_tokens": 90_000, "output_tokens": 1_000, "cache_read_input_tokens": 20_000}
        self.assertAlmostEqual(spend.cost("claude-haiku-5-5", long),
                               (90_000 * 0.50 + 1_000 * 2.50 + 20_000 * 0.05) / 1_000_000)
        short = {"input_tokens": 90_000, "output_tokens": 1_000}
        self.assertAlmostEqual(spend.cost("claude-haiku-5-5", short), (90_000 * 0.10 + 1_000 * 0.50) / 1_000_000)


class Final:
    """A stream that answers at once, as the model the request asked for (the API names the model that answered)."""

    def __init__(self, request: dict):
        self.final = BetaMessage.model_validate({
            "id": "msg_test", "type": "message", "role": "assistant", "model": request["model"],
            "content": [{"type": "text", "text": "ok"}], "stop_reason": "end_turn", "stop_sequence": None,
            "usage": {"input_tokens": 1000, "output_tokens": 100}})

    async def __aenter__(self):
        return self

    async def __aexit__(self, *exc):
        return False

    def __aiter__(self):
        return self

    async def __anext__(self):
        raise StopAsyncIteration

    async def get_final_message(self):
        return self.final


class Calls(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self) -> None:
        fresh_home()
        self.requests: list[dict] = []
        self.agent = ClaudeAgent(Charter())

        def stream(**request):
            self.requests.append(request)
            return Final(request)
        self.agent.client = SimpleNamespace(beta=SimpleNamespace(messages=SimpleNamespace(stream=stream)))

    async def test_background_calls_use_haiku_and_are_priced_as_haiku(self):
        result = await self.agent.one_shot("system", "prompt")
        self.assertEqual(self.requests[-1]["model"], "claude-haiku-5-5")
        self.assertNotIn("extra_body", self.requests[-1])
        self.assertEqual(result["usd"], round(spend.cost("claude-haiku-5-5", {"input_tokens": 1000,
                                                                                "output_tokens": 100}), 6))

    async def test_a_conversation_uses_the_agents_chat_model_and_its_price(self):
        async def ignore(_event):
            return None
        for agent_id, model in (("builder", "claude-sonnet-5-5"), ("correspondent", "claude-haiku-5-5")):
            contractor = self.agent.charter.get(agent_id)
            store = ContractorStore(agent_id)
            await self.agent.turn(contractor, store, "hello", ignore)
            self.assertEqual(self.requests[-1]["model"], model, agent_id)
            usage = json.loads((store.dir / "usage.jsonl").read_text(encoding="utf-8").splitlines()[-1])
            self.assertEqual(usage["models"], [model])
            self.assertAlmostEqual(usage["cost_usd"], spend.cost(model, {"input_tokens": 1000, "output_tokens": 100}),
                                   places=6)

    async def test_a_change_in_about_applies_from_the_next_call(self):
        models.set_model("genesis", "background", "claude-opus-5-5")
        await self.agent.one_shot("system", "prompt", agent_id="genesis")
        self.assertEqual(self.requests[-1]["model"], "claude-opus-5-5")
        self.assertEqual(self.requests[-1]["thinking"], agent_module.THINKING)


if __name__ == "__main__":
    unittest.main()
