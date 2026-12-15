output "policy_json" {
  description = "The deny document for modules/scp or modules/iam. Null when no model is blocked."
  value       = module.policy.json
}

output "policy_size" {
  description = "Characters in policy_json. An SCP holds at most 5120, an IAM managed policy 6144."
  value       = module.policy.size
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
