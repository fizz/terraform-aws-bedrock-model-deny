mock_provider "aws" {}

variables {
  policy_json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
  target_ids  = ["ou-abcd-11111111", "111111111111"]
}

run "attaches_to_each_target" {
  command = plan

  assert {
    condition     = length(aws_organizations_policy_attachment.this) == 2
    error_message = "One attachment per target."
  }
  assert {
    condition     = aws_organizations_policy.this.name == "deny-superseded-models"
    error_message = "Default name."
  }
}

run "oversized_document_fails_at_plan" {
  command = plan
  variables {
    policy_json = format("{\"Sid\":\"%05200d\"}", 0)
  }

  expect_failures = [aws_organizations_policy.this]
}
