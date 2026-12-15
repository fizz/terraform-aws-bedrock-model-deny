mock_provider "aws" {}

variables {
  policy_json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
  role_names  = ["app", "batch"]
  group_names = ["developers"]
}

run "attaches_to_roles_and_groups" {
  command = plan

  assert {
    condition     = length(aws_iam_role_policy_attachment.this) == 2 && length(aws_iam_group_policy_attachment.this) == 1 && length(aws_iam_user_policy_attachment.this) == 0
    error_message = "Two roles, one group, no users."
  }
}

run "oversized_document_fails_at_plan" {
  command = plan
  variables {
    policy_json = format("{\"Sid\":\"%06200d\"}", 0)
  }

  expect_failures = [aws_iam_policy.this]
}
