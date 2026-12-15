# The root module end to end, on saved API responses. now = 2026-04-20.
# tests/test_classify.py covers the rules case by case.

variables {
  region             = "us-east-1"
  providers_to_check = ["acme"]
  models_file        = "tests/fixtures/models.json"
  price_list_file    = "tests/fixtures/prices.json"
  now                = "2026-04-20T00:00:00Z"
}

run "defaults" {
  command = plan

  assert {
    condition     = jsonencode(output.blocked_models) == jsonencode(["acme.model-noext", "acme.model-old", "acme.widget-1"])
    error_message = "Got ${jsonencode(output.blocked_models)}"
  }
  assert {
    condition     = jsonencode(output.notice_models) == jsonencode(["acme.gadget-3", "acme.model-aging"])
    error_message = "Got ${jsonencode(output.notice_models)}"
  }
  assert {
    condition     = startswith(output.reasons["acme.gadget-3"], "denied from 2026-05-31")
    error_message = "Got ${output.reasons["acme.gadget-3"]}"
  }
  assert {
    condition     = output.policy_size > 0 && output.policy_size <= 5120
    error_message = "Three models fit in one SCP."
  }
  assert {
    condition     = jsonencode(output.blocked_model_ids) == jsonencode(["acme.model-noext-v2", "acme.model-old-20250101-v1:0", "acme.widget-1-20250101-v1:0"])
    error_message = "Got ${jsonencode(output.blocked_model_ids)}"
  }
}

run "cost_rule_off_and_extra" {
  command = plan
  variables {
    max_cost_ratio       = null
    extra_blocked_models = ["acme.model-active"]
  }

  assert {
    condition     = jsonencode(output.blocked_models) == jsonencode(["acme.model-active", "acme.model-noext", "acme.model-old"])
    error_message = "Got ${jsonencode(output.blocked_models)}"
  }
}

run "plan_policy_none_with_saved_responses" {
  command = plan

  assert {
    condition     = output.plan_policy_json == null
    error_message = "With models_file and price_list_file the plan calls nothing: got ${jsonencode(output.plan_policy_json)}"
  }
}

# The runs below would call AWS, so the classifier's result is replaced.
run "plan_policy_live_reads" {
  command = plan
  variables {
    models_file     = null
    price_list_file = null
  }
  override_data {
    target = data.external.classify
    values = {
      result = { deny = "[]", deny_ids = "[]", notice = "[]", reasons = "{}" }
    }
  }

  assert {
    condition     = jsonencode([for statement in jsondecode(output.plan_policy_json).Statement : statement.Action[0]]) == jsonencode(["bedrock:ListFoundationModels", "pricing:GetProducts"])
    error_message = "Got ${output.plan_policy_json}"
  }
}

run "plan_policy_cost_rule_off" {
  command = plan
  variables {
    models_file    = null
    max_cost_ratio = null
  }
  override_data {
    target = data.external.classify
    values = {
      result = { deny = "[]", deny_ids = "[]", notice = "[]", reasons = "{}" }
    }
  }

  assert {
    condition     = jsonencode([for statement in jsondecode(output.plan_policy_json).Statement : statement.Action[0]]) == jsonencode(["bedrock:ListFoundationModels"])
    error_message = "Got ${output.plan_policy_json}"
  }
}

run "plan_policy_pricing_profile" {
  command = plan
  variables {
    models_file     = null
    price_list_file = null
    pricing_profile = "commercial"
  }
  override_data {
    target = data.external.classify
    values = {
      result = { deny = "[]", deny_ids = "[]", notice = "[]", reasons = "{}" }
    }
  }

  assert {
    condition     = jsonencode([for statement in jsondecode(output.plan_policy_json).Statement : statement.Action[0]]) == jsonencode(["bedrock:ListFoundationModels"])
    error_message = "GetProducts runs under pricing_profile, not the plan role: got ${output.plan_policy_json}"
  }
}

run "nothing_blocked_no_document" {
  command = plan
  variables {
    now            = "2025-01-01T00:00:00Z"
    max_cost_ratio = null
  }

  assert {
    condition     = output.policy_json == null && length(output.blocked_models) == 0
    error_message = "Before any deny date there is no document."
  }
}
