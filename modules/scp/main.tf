# Attaches the deny document as a service control policy. An SCP does not
# reach the management account: deny there with modules/iam.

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

variable "target_ids" {
  description = "Roots, OUs or member accounts to attach the SCP to."
  type        = list(string)
}

variable "name" {
  description = "Name of the SCP."
  type        = string
  default     = "deny-superseded-models"
}

variable "description" {
  description = "Description of the SCP."
  type        = string
  default     = "Deny Bedrock calls to superseded models; use their successors."
}

variable "tags" {
  description = "Tags for the SCP."
  type        = map(string)
  default     = {}
}

resource "aws_organizations_policy" "this" {
  name        = var.name
  description = var.description
  type        = "SERVICE_CONTROL_POLICY"
  content     = var.policy_json
  tags        = var.tags

  lifecycle {
    precondition {
      condition     = length(var.policy_json) <= 5120
      error_message = "The document has ${length(var.policy_json)} characters; an SCP holds 5120. Block fewer models, set include_mantle = false, or attach with modules/iam (6144)."
    }
  }
}

resource "aws_organizations_policy_attachment" "this" {
  for_each = toset(var.target_ids)

  policy_id = aws_organizations_policy.this.id
  target_id = each.value
}

output "policy_id" {
  description = "ID of the SCP."
  value       = aws_organizations_policy.this.id
}
