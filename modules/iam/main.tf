# Attaches the deny document as an IAM managed policy, for accounts an SCP
# does not reach (the management account) or orgs without SCPs.

terraform {
  required_version = ">= 1.7"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

variable "policy_json" {
  description = "The deny document: policy_json from the root module, or json from modules/policy."
  type        = string
}

variable "role_names" {
  description = "IAM roles to attach the policy to."
  type        = list(string)
  default     = []
}

variable "group_names" {
  description = "IAM groups to attach the policy to."
  type        = list(string)
  default     = []
}

variable "user_names" {
  description = "IAM users to attach the policy to."
  type        = list(string)
  default     = []
}

variable "name" {
  description = "Name of the IAM policy. An IAM Identity Center permission set can attach it by this name in each account."
  type        = string
  default     = "deny-superseded-models"
}

variable "path" {
  description = "Path of the IAM policy."
  type        = string
  default     = "/"
}

variable "description" {
  description = "Description of the IAM policy."
  type        = string
  default     = "Deny Bedrock calls to superseded models; use their successors."
}

variable "tags" {
  description = "Tags for the IAM policy."
  type        = map(string)
  default     = {}
}

resource "aws_iam_policy" "this" {
  name        = var.name
  path        = var.path
  description = var.description
  policy      = var.policy_json
  tags        = var.tags

  lifecycle {
    precondition {
      condition     = length(var.policy_json) <= 6144
      error_message = "The document has ${length(var.policy_json)} characters; an IAM managed policy holds 6144. Block fewer models or set include_mantle = false."
    }
  }
}

resource "aws_iam_role_policy_attachment" "this" {
  for_each = toset(var.role_names)

  role       = each.value
  policy_arn = aws_iam_policy.this.arn
}

resource "aws_iam_group_policy_attachment" "this" {
  for_each = toset(var.group_names)

  group      = each.value
  policy_arn = aws_iam_policy.this.arn
}

resource "aws_iam_user_policy_attachment" "this" {
  for_each = toset(var.user_names)

  user       = each.value
  policy_arn = aws_iam_policy.this.arn
}

output "policy_arn" {
  description = "ARN of the IAM policy."
  value       = aws_iam_policy.this.arn
}
