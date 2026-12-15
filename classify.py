"""Terraform external data source: find the superseded Bedrock models.

A model is denied when one of two rules fires, unless allow_until keeps it:

  lifecycle  The model is LEGACY and now is within deny_lead_days of its
             publicExtendedAccessTime (the date its price rises), or of its
             endOfLifeTime when it has no extended access.
  cost       A newer ACTIVE model of the same family exists, the old model
             costs more than max_cost_ratio times as much per blended token,
             and cost_notice_days have passed since the newer model launched.

A model that a rule will deny later is in notice: tell its callers to move.

The family of a model is its ID without version numbers:
anthropic.claude-sonnet-4-5 and anthropic.claude-sonnet-5-5 are both
anthropic.claude-sonnet; openai.gpt-5.6-luna is openai.gpt-luna.

Query keys (all strings, as the external provider requires):
  region, providers (JSON list), deny_lead_days, max_cost_ratio ("" turns the
  cost rule off), cost_notice_days, price_weights (JSON object), now (RFC 3339),
  allow_until (JSON object), extra (JSON list), pricing_region, pricing_profile
Returns deny (bases), deny_ids (exact model IDs of deny and extra, for the
policy), notice (bases) and reasons, each JSON-encoded.
Optional: models_file, price_list_file (saved API responses, used instead of
calling AWS; tests use them, and so does a GovCloud run, where the Pricing API
is out of reach).
"""
import json
import re
import subprocess
import sys
from datetime import datetime, timedelta

# anthropic.claude-sonnet-4-5-20250929-v1:0 -> anthropic.claude-sonnet-4-5
# anthropic.claude-opus-4-6-v1 -> anthropic.claude-opus-4-6
# openai.gpt-oss-20b-1:0 -> openai.gpt-oss-20b
VERSION_SUFFIX = re.compile(r"(-\d{8})?(-v\d+)?(-\d+:\d+|:\d+)?(:\d+k)?$")
VERSION_TOKEN = re.compile(r"^v?\d+(\.\d+)*$")
CONTEXT_VARIANT = re.compile(r":\d+k$")

# Two generations of usage type names. Batch, latency-optimized, long-context,
# ultrafast and cache-write prices are left out: the comparison is on-demand.
USAGE_OLD = re.compile(r"^(InputTokenCount|OutputTokenCount|CacheReadInputTokenCount)(_Global)?-Units$")
USAGE_NEW = re.compile(r"^(input_tokens|output_tokens|cache_read_tokens|cached_input_tokens)(_global)?_standard-Units$")
KIND = {
    "InputTokenCount": "input",
    "input_tokens": "input",
    "OutputTokenCount": "output",
    "output_tokens": "output",
    "CacheReadInputTokenCount": "cache_read",
    "cache_read_tokens": "cache_read",
    "cached_input_tokens": "cache_read",
}
PRICING_SERVICE_CODES = ("AmazonBedrockFoundationModels", "AmazonBedrock")


def parse_time(value):
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


def day(value):
    return value.strftime("%Y-%m-%d")


def base_id(model_id):
    return VERSION_SUFFIX.sub("", model_id)


def family(model_base):
    provider, _, name = model_base.partition(".")
    kept = [token for token in name.split("-") if not VERSION_TOKEN.match(token)]
    return f"{provider}.{'-'.join(kept)}"


def name_key(text):
    return re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")


def aws_json(args, profile):
    command = ["aws", *args, "--output", "json"]
    if profile:
        command += ["--profile", profile]
    result = subprocess.run(command, check=True, capture_output=True, text=True)
    return json.loads(result.stdout)


def load_models(query, providers):
    if query.get("models_file"):
        with open(query["models_file"]) as handle:
            return json.load(handle)["modelSummaries"]
    models = []
    for provider in providers:
        response = aws_json(
            ["bedrock", "list-foundation-models", "--region", query["region"], "--by-provider", provider],
            None,
        )
        models += response["modelSummaries"]
    return models


def load_price_list(query, providers):
    if query.get("price_list_file"):
        with open(query["price_list_file"]) as handle:
            return json.load(handle)["PriceList"]
    price_list = []
    for service_code in PRICING_SERVICE_CODES:
        for provider in providers:
            response = aws_json(
                [
                    "pricing", "get-products",
                    "--region", query.get("pricing_region") or "us-east-1",
                    "--service-code", service_code,
                    "--filters",
                    f"Type=TERM_MATCH,Field=provider,Value={provider}",
                    f"Type=TERM_MATCH,Field=regionCode,Value={query['region']}",
                ],
                query.get("pricing_profile") or None,
            )
            price_list += response["PriceList"]
    return price_list


def parse_prices(price_list, region):
    """Return {name_key: {"global"|"regional": {kind: USD per 1M tokens}}}."""
    prices = {}
    for raw in price_list:
        item = json.loads(raw) if isinstance(raw, str) else raw
        attrs = item["product"]["attributes"]
        if attrs.get("regionCode") != region or not attrs.get("model"):
            continue
        usage = re.sub(r"^[A-Z0-9]+_", "", attrs.get("usagetype", "").split(":")[-1])
        match = USAGE_OLD.match(usage) or USAGE_NEW.match(usage)
        if not match:
            continue
        kind = KIND[match.group(1)]
        scope = "global" if match.group(2) else "regional"

        key = name_key(attrs["model"])
        provider = name_key(attrs.get("provider", ""))
        if provider and key.startswith(provider + "-"):
            key = key[len(provider) + 1:]

        for term in item["terms"].get("OnDemand", {}).values():
            for dimension in term["priceDimensions"].values():
                usd = float(dimension["pricePerUnit"]["USD"])
                slot = prices.setdefault(key, {}).setdefault(scope, {})
                # Two prices for one slot happen on retired models. Keep the
                # lower one: it can only make the old model look cheaper.
                slot[kind] = min(usd, slot.get(kind, usd))
    return prices


def blended_ratio(old, new, weights):
    """Cost of old over cost of new per blended token, or (None, None).

    Compares the same variant on both sides: global when both list global
    prices, else regional. Uses only the components both list, with the
    weights scaled to sum to one over them.
    """
    for scope in ("global", "regional"):
        old_scope, new_scope = old.get(scope, {}), new.get(scope, {})
        kinds = [kind for kind, weight in weights.items() if weight > 0 and kind in old_scope and kind in new_scope]
        if "input" in kinds and "output" in kinds:
            total = sum(weights[kind] for kind in kinds)
            old_cost = sum(weights[kind] * old_scope[kind] for kind in kinds) / total
            new_cost = sum(weights[kind] * new_scope[kind] for kind in kinds) / total
            return old_cost / new_cost, scope
    return None, None


def lifecycle_rule(life, deny_lead):
    """Return (deny_at, reason) for a LEGACY model, or (None, None)."""
    if life.get("status") != "LEGACY":
        return None, None
    if life.get("publicExtendedAccessTime"):
        rise = parse_time(life["publicExtendedAccessTime"])
        return rise - deny_lead, f"legacy, price rises {day(rise)}"
    if life.get("endOfLifeTime"):
        end = parse_time(life["endOfLifeTime"])
        return end - deny_lead, f"legacy, end of life {day(end)}"
    return None, None


def cost_rule(model_base, start, families, prices, weights, max_ratio, notice):
    """Return (deny_at, reason) when a cheaper successor exists, or (None, None)."""
    if max_ratio is None:
        return None, None
    successor = families.get(family(model_base))
    if not successor or successor["base"] == model_base:
        return None, None
    if start is not None and start >= successor["start"]:
        return None, None
    old_prices = prices.get(name_key(model_base.partition(".")[2]))
    new_prices = prices.get(name_key(successor["base"].partition(".")[2]))
    if not old_prices or not new_prices:
        return None, None
    ratio, scope = blended_ratio(old_prices, new_prices, weights)
    if ratio is None or ratio <= max_ratio:
        return None, None
    reason = f"costs {ratio:.2f}x {successor['base']} ({scope} prices), out since {day(successor['start'])}"
    return successor["start"] + notice, reason


def newest_active(models):
    """Return {family: {"base", "start"}} for the newest ACTIVE model of each family."""
    families = {}
    for model in models:
        life = model.get("modelLifecycle") or {}
        if life.get("status") != "ACTIVE" or not life.get("startOfLifeTime"):
            continue
        model_base = base_id(model["modelId"])
        start = parse_time(life["startOfLifeTime"])
        current = families.get(family(model_base))
        if current is None or start > current["start"]:
            families[family(model_base)] = {"base": model_base, "start": start}
    return families


def classify(models, prices, now, deny_lead, max_ratio, notice, weights, allow_until):
    families = newest_active(models)
    deny, waiting, reasons = set(), set(), {}

    for model in models:
        life = model.get("modelLifecycle") or {}
        model_base = base_id(model["modelId"])
        if model_base in reasons:
            continue
        start = parse_time(life["startOfLifeTime"]) if life.get("startOfLifeTime") else None

        found = [
            (deny_at, reason)
            for deny_at, reason in (
                lifecycle_rule(life, deny_lead),
                cost_rule(model_base, start, families, prices, weights, max_ratio, notice),
            )
            if deny_at is not None
        ]
        if not found:
            continue

        deny_at = min(when for when, _ in found)
        text = "; ".join(reason for _, reason in found)
        held = model_base in allow_until and parse_time(allow_until[model_base]) > now
        if held:
            waiting.add(model_base)
            reasons[model_base] = f"allowed until {allow_until[model_base][:10]}: {text}"
        elif now >= deny_at:
            deny.add(model_base)
            reasons[model_base] = f"denied: {text}"
        else:
            waiting.add(model_base)
            reasons[model_base] = f"denied from {day(deny_at)}: {text}"
    return sorted(deny), sorted(waiting), reasons


def model_ids(models, wanted):
    """Exact model IDs for each wanted entry (a base or a full ID).

    Context-window variants (:200k) are left out: only provisioned throughput
    reaches them, through a provisioned-model ARN. An entry no listed model
    matches is kept as written.
    """
    ids = set()
    for entry in wanted:
        found = {
            model["modelId"]
            for model in models
            if entry in (model["modelId"], base_id(model["modelId"])) and not CONTEXT_VARIANT.search(model["modelId"])
        }
        ids |= found or {entry}
    return sorted(ids)


def main():
    query = json.load(sys.stdin)
    providers = json.loads(query["providers"])
    max_ratio = float(query["max_cost_ratio"]) if query.get("max_cost_ratio") else None
    extra = json.loads(query.get("extra") or "[]")

    models = load_models(query, providers)
    prices = parse_prices(load_price_list(query, providers), query["region"]) if max_ratio is not None else {}

    deny, waiting, reasons = classify(
        models,
        prices,
        now=parse_time(query["now"]),
        deny_lead=timedelta(days=int(query["deny_lead_days"])),
        max_ratio=max_ratio,
        notice=timedelta(days=int(query["cost_notice_days"])),
        weights={kind: float(weight) for kind, weight in json.loads(query["price_weights"]).items()},
        allow_until=json.loads(query.get("allow_until") or "{}"),
    )
    json.dump(
        {
            "deny": json.dumps(deny),
            "deny_ids": json.dumps(model_ids(models, sorted(set(deny) | set(extra)))),
            "notice": json.dumps(waiting),
            "reasons": json.dumps(reasons),
        },
        sys.stdout,
    )


if __name__ == "__main__":
    main()
