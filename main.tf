# Decides which models are superseded on every plan, then builds the deny
# document. Attach it with modules/scp or modules/iam.

data "external" "classify" {
  program = ["python", "-I", "${path.module}/classify.py"]

  query = merge(
    {
      region           = var.region
      providers        = jsonencode(var.providers_to_check)
      deny_lead_days   = tostring(var.deny_lead_days)
      max_cost_ratio   = var.max_cost_ratio == null ? "" : tostring(var.max_cost_ratio)
      cost_notice_days = tostring(var.cost_notice_days)
      price_weights    = jsonencode(var.price_weights)
      now              = coalesce(var.now, plantimestamp())
      allow_until      = jsonencode(var.allow_until)
      extra            = jsonencode(var.extra_blocked_models)
      pricing_region   = var.pricing_region
      pricing_profile  = var.pricing_profile == null ? "" : var.pricing_profile
    },
    var.models_file == null ? {} : { models_file = var.models_file },
    var.price_list_file == null ? {} : { price_list_file = var.price_list_file },
  )
}

locals {
  blocked_models = sort(distinct(concat(
    jsondecode(data.external.classify.result.deny),
    var.extra_blocked_models,
  )))
}

# What the principal that plans needs, from the same inputs that decide which
# AWS calls classify.py makes. Neither action takes a resource ARN.
locals {
  plan_calls_bedrock = var.models_file == null
  plan_calls_pricing = (
    var.max_cost_ratio != null &&
    var.price_list_file == null &&
    var.pricing_profile == null
  )

  plan_policy_statements = concat(
    local.plan_calls_bedrock ? [{
      Sid      = "ReadFoundationModels"
      Effect   = "Allow"
      Action   = ["bedrock:ListFoundationModels"]
      Resource = "*"
    }] : [],
    local.plan_calls_pricing ? [{
      Sid      = "ReadPriceList"
      Effect   = "Allow"
      Action   = ["pricing:GetProducts"]
      Resource = "*"
    }] : [],
  )
}

module "policy" {
  source = "./modules/policy"

  model_ids      = jsondecode(data.external.classify.result.deny_ids)
  partition      = var.partition
  include_mantle = var.include_mantle
}
