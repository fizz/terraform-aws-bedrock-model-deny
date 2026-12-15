# Plans the deny list every week. Run it from .github/workflows/weekly.yml.

terraform {
  required_version = ">= 1.7"
  backend "s3" {}
}

module "superseded" {
  source = "../.."
  region = "us-east-1"
}

output "blocked_models" {
  description = "Models denied now."
  value       = module.superseded.blocked_models
}

output "notice_models" {
  description = "Models a rule will deny later."
  value       = module.superseded.notice_models
}

output "reasons" {
  description = "Why each model is listed, and from when."
  value       = module.superseded.reasons
}
