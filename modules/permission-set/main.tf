# Attaches the deny to IAM Identity Center permission sets. Identity Center
# users sign in through AWSReservedSSO_* roles, which IAM protects, so
# modules/iam cannot attach to them. A permission set references a customer
# managed policy by name: create it with modules/iam in every account the
# permission set is assigned to, the management account included.

terraform {
  required_version = ">= 1.7"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

variable "instance_arn" {
  description = "ARN of the IAM Identity Center instance."
  type        = string
}

variable "permission_set_arns" {
  description = "Permission sets to attach the deny to."
  type        = list(string)
}

variable "policy_name" {
  description = "Name of the customer managed policy that modules/iam created."
  type        = string
  default     = "deny-superseded-models"
}

variable "policy_path" {
  description = "Path of the customer managed policy."
  type        = string
  default     = "/"
}

resource "aws_ssoadmin_customer_managed_policy_attachment" "this" {
  for_each = toset(var.permission_set_arns)

  instance_arn       = var.instance_arn
  permission_set_arn = each.value

  customer_managed_policy_reference {
    name = var.policy_name
    path = var.policy_path
  }
}

output "attached_permission_sets" {
  description = "Permission sets that reference the deny policy."
  value       = keys(aws_ssoadmin_customer_managed_policy_attachment.this)
}
