output "policy_json" {
  description = "The deny document for modules/scp or modules/iam. Null when no model is blocked."
  value       = module.policy.json
}

output "policy_size" {
  description = "Characters in policy_json. An SCP holds at most 5120, an IAM managed policy 6144."
  value       = module.policy.size
}

output "plan_policy_json" {
  description = "IAM policy for the principal that plans this module: the read actions its inputs make it call. Null when it calls nothing with the run's own credentials. With pricing_profile set, pricing:GetProducts belongs to that profile's principal and is left out."
  value = length(local.plan_policy_statements) == 0 ? null : jsonencode({
    Version   = "2012-10-17"
    Statement = local.plan_policy_statements
  })
}

output "blocked_models" {
  description = "Models denied now: the rules' list plus extra_blocked_models."
  value       = local.blocked_models
}

output "blocked_model_ids" {
  description = "The exact model IDs in the policy: every listed version of each blocked model."
  value       = jsondecode(data.external.classify.result.deny_ids)
}

output "notice_models" {
  description = "Models a rule will deny later, or that allow_until is holding. Tell the teams that call them to move."
  value       = jsondecode(data.external.classify.result.notice)
}

output "reasons" {
  description = "Why each model in blocked_models or notice_models is there, and from when."
  value       = jsondecode(data.external.classify.result.reasons)
}
