"""Unit tests for classify.py. Run: python -I tests/test_classify.py -v"""
import json
import pathlib
import unittest
from datetime import timedelta

ROOT = pathlib.Path(__file__).resolve().parent.parent
FIXTURES = ROOT / "tests" / "fixtures"

namespace = {"__name__": "classify"}
exec(compile((ROOT / "classify.py").read_text(), "classify.py", "exec"), namespace)
base_id = namespace["base_id"]
family = namespace["family"]
parse_prices = namespace["parse_prices"]
blended_ratio = namespace["blended_ratio"]
classify = namespace["classify"]
parse_time = namespace["parse_time"]

WEIGHTS = {"input": 0.15, "cache_read": 0.75, "output": 0.10}


def load(name, key):
    return json.loads((FIXTURES / name).read_text())[key]


def run(**overrides):
    arguments = dict(
        models=load("models.json", "modelSummaries"),
        prices=parse_prices(load("prices.json", "PriceList"), "us-east-1"),
        now=parse_time("2026-04-20T00:00:00Z"),
        deny_lead=timedelta(days=30),
        max_ratio=1.5,
        notice=timedelta(days=60),
        weights=WEIGHTS,
        allow_until={},
    )
    arguments.update(overrides)
    return classify(**arguments)


class Ids(unittest.TestCase):
    def test_base_id_strips_version_suffixes(self):
        cases = {
            "anthropic.claude-sonnet-4-5-20250929-v1:0": "anthropic.claude-sonnet-4-5",
            "anthropic.claude-opus-4-6-v1": "anthropic.claude-opus-4-6",
            "anthropic.claude-3-sonnet-20240229-v1:0:200k": "anthropic.claude-3-sonnet",
            "openai.gpt-oss-20b-1:0": "openai.gpt-oss-20b",
            "openai.gpt-5.6-luna": "openai.gpt-5.6-luna",
            "anthropic.claude-sonnet-5-5": "anthropic.claude-sonnet-5-5",
        }
        for model_id, expected in cases.items():
            self.assertEqual(base_id(model_id), expected, model_id)

    def test_family_drops_version_numbers_only(self):
        cases = {
            "anthropic.claude-sonnet-4-5": "anthropic.claude-sonnet",
            "anthropic.claude-3-5-sonnet": "anthropic.claude-sonnet",
            "openai.gpt-5.6-luna": "openai.gpt-luna",
            "openai.gpt-oss-20b": "openai.gpt-oss-20b",
            "openai.gpt-5.4": "openai.gpt",
        }
        for model_base, expected in cases.items():
            self.assertEqual(family(model_base), expected, model_base)


class Prices(unittest.TestCase):
    def setUp(self):
        self.prices = parse_prices(load("prices.json", "PriceList"), "us-east-1")

    def test_both_usage_type_generations_and_provider_prefix(self):
        self.assertEqual(self.prices["widget-1"]["global"], {"input": 3.0, "output": 15.0, "cache_read": 0.3})
        self.assertEqual(self.prices["widget-2"]["global"], {"input": 2.0, "output": 10.0, "cache_read": 0.1})
        self.assertEqual(self.prices["widget-1-5"]["global"]["input"], 2.5)

    def test_batch_ultrafast_and_other_regions_are_ignored(self):
        self.assertNotIn("regional", self.prices["widget-2"])
        self.assertEqual(self.prices["gadget-4"]["global"]["input"], 2.0)

    def test_regional_fallback_when_one_side_has_no_global(self):
        ratio, scope = blended_ratio(self.prices["gadget-3"], self.prices["gadget-4"], WEIGHTS)
        self.assertEqual(scope, "regional")
        self.assertAlmostEqual(ratio, (0.6 * 10 + 0.4 * 50) / (0.6 * 2.2 + 0.4 * 11))

    def test_global_compare_uses_cache_reads(self):
        ratio, scope = blended_ratio(self.prices["widget-1"], self.prices["widget-2"], WEIGHTS)
        self.assertEqual(scope, "global")
        self.assertAlmostEqual(ratio, 2.175 / 1.375)


class Classify(unittest.TestCase):
    def test_defaults(self):
        deny, notice, reasons = run()
        self.assertEqual(deny, ["acme.model-noext", "acme.model-old", "acme.widget-1"])
        self.assertEqual(notice, ["acme.gadget-3", "acme.model-aging"])
        self.assertIn("costs 1.58x acme.widget-2", reasons["acme.widget-1"])
        self.assertTrue(reasons["acme.gadget-3"].startswith("denied from 2026-05-31: costs 4.55x acme.gadget-4 (regional prices)"))

    def test_below_ratio_and_unpriced_models_are_left_alone(self):
        _, _, reasons = run()
        for model_base in ("acme.widget-1-5", "acme.widget-1.5", "acme.thing-1", "acme.widget-2", "acme.model-active"):
            self.assertNotIn(model_base, reasons)

    def test_cost_rule_off(self):
        deny, notice, _ = run(max_ratio=None)
        self.assertEqual(deny, ["acme.model-noext", "acme.model-old"])
        self.assertEqual(notice, ["acme.model-aging"])

    def test_longer_lead_denies_aging(self):
        deny, _, _ = run(deny_lead=timedelta(days=60))
        self.assertIn("acme.model-aging", deny)

    def test_shorter_notice_denies_gadget(self):
        deny, _, _ = run(notice=timedelta(days=10))
        self.assertIn("acme.gadget-3", deny)

    def test_allow_until_holds_a_model(self):
        deny, notice, reasons = run(allow_until={"acme.widget-1": "2026-05-01T00:00:00Z"})
        self.assertNotIn("acme.widget-1", deny)
        self.assertIn("acme.widget-1", notice)
        self.assertTrue(reasons["acme.widget-1"].startswith("allowed until 2026-05-01"))

    def test_expired_allow_until_denies(self):
        deny, _, _ = run(allow_until={"acme.widget-1": "2026-04-01T00:00:00Z"})
        self.assertIn("acme.widget-1", deny)


class ModelIds(unittest.TestCase):
    def test_exact_ids_without_context_variants(self):
        model_ids = namespace["model_ids"]
        models = load("models.json", "modelSummaries")
        self.assertEqual(
            model_ids(models, ["acme.widget-1", "acme.gadget-3", "acme.not-listed"]),
            ["acme.gadget-3-v1", "acme.not-listed", "acme.widget-1-20250101-v1:0"],
        )


if __name__ == "__main__":
    unittest.main()
