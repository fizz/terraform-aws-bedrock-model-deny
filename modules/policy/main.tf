# Builds the deny document from a list of model IDs. No provider, no resources:
# the scp and iam submodules attach it.

terraform {
  required_version = ">= 1.7"
}

variable "model_ids" {
  description = "Exact Bedrock model IDs to deny, as list-foundation-models gives them: anthropic.claude-sonnet-4-5-20250929-v1:0, openai.gpt-5.6-luna. The root module's classifier finds them."
  type        = list(string)

  validation {
    condition     = alltrue([for model in var.model_ids : can(regex("^[a-z0-9-]+\\.[a-z0-9.:-]+$", model))])
    error_message = "Each entry is <provider>.<model>, for example anthropic.claude-sonnet-4-5-20250929-v1:0 or openai.gpt-5.6-luna."
  }
}

variable "partition" {
  description = "AWS partition: aws, aws-us-gov or aws-cn."
  type        = string
  default     = "aws"
}

variable "actions" {
  description = "Bedrock runtime actions to deny on the model ARNs."
  type        = list(string)
  default = [
    "bedrock:InvokeModel",
    "bedrock:InvokeModelWithResponseStream",
    "bedrock:CreateModelInvocationJob",
  ]
}

variable "include_mantle" {
  description = "Also deny the models on Bedrock Mantle, the OpenAI-compatible endpoint, which has its own IAM service and no model ARN."
  type        = bool
  default     = true
}

variable "sid_prefix" {
  description = "Prefix of the statement IDs."
  type        = string
  default     = "DenySupersededModels"
}

locals {
  # Exact IDs, never a trailing *: anthropic.claude-opus-4* would also deny
  # claude-opus-4-1 through claude-opus-4-8. The one wildcard is the
  # geography prefix of an inference profile (us., eu., global., us-gov.),
  # whose ID is that prefix and the model ID.
  resources = flatten([
    for model in var.model_ids : [
      "arn:${var.partition}:bedrock:*::foundation-model/${model}",
      "arn:${var.partition}:bedrock:*:*:inference-profile/*.${model}",
    ]
  ])

  # Mantle names the model in the bedrock-mantle:Model condition key without
  # a version suffix (anthropic.claude-haiku-4-5), with or without the
  # geography prefix.
  mantle_bases = distinct([
    for model in var.model_ids : replace(model, "/(-\\d{8})?(-v\\d+)?(-\\d+:\\d+|:\\d+)?(:\\d+k)?$/", "")
  ])
  mantle_values = flatten([for model in local.mantle_bases : [model, "*.${model}"]])

  runtime_statement = {
    Sid      = "${var.sid_prefix}Runtime"
    Effect   = "Deny"
    Action   = var.actions
    Resource = local.resources
  }

  mantle_statement = {
    Sid       = "${var.sid_prefix}Mantle"
    Effect    = "Deny"
    Action    = ["bedrock-mantle:CreateInference"]
    Resource  = "*"
    Condition = { StringLike = { "bedrock-mantle:Model" = local.mantle_values } }
  }

  # jsonencode each statement first: the two objects differ in shape, and a
  # conditional over tuples of different lengths does not type-check.
  statements = concat(
    [jsonencode(local.runtime_statement)],
    var.include_mantle ? [jsonencode(local.mantle_statement)] : [],
  )

  document = length(var.model_ids) == 0 ? null : "{\"Version\":\"2012-10-17\",\"Statement\":[${join(",", local.statements)}]}"
}

output "json" {
  description = "Deny policy document, usable as an SCP or an IAM policy. Null when model_ids is empty."
  value       = local.document
}

output "resources" {
  description = "The model ARN patterns the policy denies."
  value       = local.resources
}

output "mantle_models" {
  description = "The bedrock-mantle:Model patterns the policy denies. Empty when include_mantle is false."
  value       = var.include_mantle ? local.mantle_values : []
}

output "size" {
  description = "Characters in the document. An SCP holds at most 5120; an IAM managed policy 6144."
  value       = local.document == null ? 0 : length(local.document)
}
