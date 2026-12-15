variable "region" {
  description = "Region to read model lifecycles and prices for. Dates and prices differ per Region: read the Region you deny in."
  type        = string
}

variable "partition" {
  description = "AWS partition of the ARNs in the policy: aws, aws-us-gov or aws-cn."
  type        = string
  default     = "aws"
}

variable "providers_to_check" {
  description = "Bedrock model providers to classify, as list-foundation-models --by-provider takes them."
  type        = list(string)
  default     = ["anthropic", "openai"]
}

variable "deny_lead_days" {
  description = "Lifecycle rule: deny a LEGACY model this many days before its public extended access (higher price) starts, or before its end of life when it has none."
  type        = number
  default     = 30
}

variable "max_cost_ratio" {
  description = "Cost rule: deny a model that costs more than this many times its family's newest ACTIVE model per blended token. null turns the rule off."
  type        = number
  default     = 1.5
}

variable "cost_notice_days" {
  description = "Cost rule: days after the newer model's launch before the older one is denied. Until then it is in notice_models."
  type        = number
  default     = 60
}

variable "price_weights" {
  description = "Share of input, cache_read and output tokens in the blended price. The default is an agent workload, which is mostly cache reads."
  type        = map(number)
  default = {
    input      = 0.15
    cache_read = 0.75
    output     = 0.10
  }

  validation {
    condition     = alltrue([for kind in keys(var.price_weights) : contains(["input", "cache_read", "output"], kind)])
    error_message = "price_weights takes the keys input, cache_read and output."
  }
}

variable "extra_blocked_models" {
  description = "Models to deny whatever the rules say, as <provider>.<model>."
  type        = list(string)
  default     = []
}

variable "allow_until" {
  description = "Per-model exception: keep a model allowed until this RFC 3339 time, whatever the rules say. Keys are <provider>.<model> without a version suffix."
  type        = map(string)
  default     = {}
}

variable "include_mantle" {
  description = "Also deny the models on Bedrock Mantle, the OpenAI-compatible endpoint."
  type        = bool
  default     = true
}

variable "pricing_region" {
  description = "Endpoint of the Price List API. It answers in us-east-1, eu-central-1 and ap-south-1 only, for every Region."
  type        = string
  default     = "us-east-1"
}

variable "pricing_profile" {
  description = "AWS CLI profile for the Price List API. Set it when the run's own credentials are in another partition, such as GovCloud."
  type        = string
  default     = null
}

variable "now" {
  description = "Evaluation time (RFC 3339). Default: plan time."
  type        = string
  default     = null
}

variable "models_file" {
  description = "Path to a saved list-foundation-models response, used instead of calling AWS."
  type        = string
  default     = null
}

variable "price_list_file" {
  description = "Path to a saved pricing get-products response, used instead of calling AWS."
  type        = string
  default     = null
}
