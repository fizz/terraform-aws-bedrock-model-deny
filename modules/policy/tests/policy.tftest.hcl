# IAM globs know only * and ?. The match tests turn each pattern into a regex
# the same way, then check which model IDs and Mantle names it reaches.

variables {
  model_ids = ["anthropic.claude-opus-4-20250514-v1:0", "anthropic.claude-opus-4-6-v1"]
}

run "govcloud_both_arn_shapes" {
  command = plan
  variables {
    model_ids = ["acme.model-old-20250101-v1:0"]
    partition = "aws-us-gov"
  }

  assert {
    condition = jsonencode(output.resources) == jsonencode([
      "arn:aws-us-gov:bedrock:*::foundation-model/acme.model-old-20250101-v1:0",
      "arn:aws-us-gov:bedrock:*:*:inference-profile/*.acme.model-old-20250101-v1:0",
    ])
    error_message = "Expected the exact foundation-model and inference-profile ARNs in aws-us-gov."
  }
  assert {
    condition     = jsonencode(output.mantle_models) == jsonencode(["acme.model-old", "*.acme.model-old"])
    error_message = "Mantle takes the model without its version suffix."
  }
}

run "blocked_models_match_in_every_form" {
  command = plan

  assert {
    condition = alltrue([
      for name in [
        "arn:aws:bedrock:us-east-1::foundation-model/anthropic.claude-opus-4-20250514-v1:0",
        "arn:aws:bedrock:us-east-1:111111111111:inference-profile/us.anthropic.claude-opus-4-20250514-v1:0",
        "arn:aws:bedrock:us-east-1:111111111111:inference-profile/global.anthropic.claude-opus-4-6-v1",
        ] : anytrue([
          for pattern in output.resources :
          can(regex("^${replace(replace(replace(pattern, ".", "\\."), "*", ".*"), "?", ".")}$", name))
      ])
    ])
    error_message = "Each blocked model is denied by foundation-model and inference-profile ARN."
  }
  assert {
    condition = alltrue([
      for name in ["anthropic.claude-opus-4", "us.anthropic.claude-opus-4", "anthropic.claude-opus-4-6"] : anytrue([
        for pattern in output.mantle_models :
        can(regex("^${replace(replace(replace(pattern, ".", "\\."), "*", ".*"), "?", ".")}$", name))
      ])
    ])
    error_message = "Each blocked model is denied on Mantle, with and without a geography prefix."
  }
}

run "newer_models_sharing_the_prefix_do_not_match" {
  command = plan

  assert {
    condition = !anytrue(flatten([
      for name in [
        "arn:aws:bedrock:us-east-1::foundation-model/anthropic.claude-opus-4-1-20250805-v1:0",
        "arn:aws:bedrock:us-east-1::foundation-model/anthropic.claude-opus-4-8",
        "arn:aws:bedrock:us-east-1:111111111111:inference-profile/global.anthropic.claude-opus-4-8",
        ] : [
        for pattern in output.resources :
        can(regex("^${replace(replace(replace(pattern, ".", "\\."), "*", ".*"), "?", ".")}$", name))
      ]
    ]))
    error_message = "A deny on claude-opus-4 must not reach claude-opus-4-1 or 4-8."
  }
  assert {
    condition = !anytrue(flatten([
      for name in ["anthropic.claude-opus-4-1", "anthropic.claude-opus-4-8", "global.anthropic.claude-opus-4-8"] : [
        for pattern in output.mantle_models :
        can(regex("^${replace(replace(replace(pattern, ".", "\\."), "*", ".*"), "?", ".")}$", name))
      ]
    ]))
    error_message = "Nor on Mantle."
  }
}

run "mantle_statement_on_by_default" {
  command = plan

  assert {
    condition     = length(jsondecode(output.json).Statement) == 2 && jsondecode(output.json).Statement[1].Action[0] == "bedrock-mantle:CreateInference"
    error_message = "The Mantle statement is the second statement."
  }
  assert {
    condition     = output.size == length(output.json)
    error_message = "size counts the document."
  }
}

run "mantle_off" {
  command = plan
  variables {
    include_mantle = false
  }

  assert {
    condition     = length(jsondecode(output.json).Statement) == 1 && length(output.mantle_models) == 0
    error_message = "include_mantle = false leaves one statement."
  }
}

run "empty_list_no_document" {
  command = plan
  variables {
    model_ids = []
  }

  assert {
    condition     = output.json == null && output.size == 0
    error_message = "An empty list yields no policy document."
  }
}
