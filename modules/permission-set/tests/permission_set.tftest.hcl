mock_provider "aws" {}

variables {
  instance_arn        = "arn:aws:sso:::instance/ssoins-1111111111111111"
  permission_set_arns = ["arn:aws:sso:::permissionSet/ssoins-1111111111111111/ps-aaaa", "arn:aws:sso:::permissionSet/ssoins-1111111111111111/ps-bbbb"]
}

run "one_attachment_per_permission_set" {
  command = plan

  assert {
    condition     = length(aws_ssoadmin_customer_managed_policy_attachment.this) == 2
    error_message = "One attachment per permission set."
  }
}
