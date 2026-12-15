# terraform-aws-bedrock-model-deny

Deny Amazon Bedrock calls to superseded models, computed fresh on every plan.

One project spent $285 in a week on a superseded model, a $1,400-a-month pace. The successor charged a third as much for cache reads. This module takes the choice away once a better, cheaper model exists.

## How a model gets denied

The module reads `list-foundation-models` and the Price List API in the Region you deny in, then applies two rules:

| Rule | A model is denied when | Default |
|---|---|---|
| Lifecycle | It is LEGACY and its public extended access (the price rise), or its end of life, is within `deny_lead_days` | 30 days |
| Cost | A newer ACTIVE model of the same family exists, the old one costs more than `max_cost_ratio` times as much per blended token, and `cost_notice_days` have passed since the newer one launched | 1.5x, 60 days |

A model's family is its ID without version numbers: `anthropic.claude-sonnet-4-5` and `anthropic.claude-sonnet-5-5` are `anthropic.claude-sonnet`, `openai.gpt-5.6-luna` is `openai.gpt-luna`. The newest ACTIVE member is the successor. No vendor table to maintain.

The blended price weights input, cache-read and output tokens (`price_weights`, default 15/75/10, an agent workload). Both models are compared on the same variant: global prices when both list them, else regional, over the components both list.

Models a rule will deny later are in `notice_models`, with the date in `reasons`. `allow_until` holds a model past its date; `extra_blocked_models` denies one regardless.

## Usage

```hcl
module "superseded" {
  source = "fizz/bedrock-model-deny/aws"
  region = "us-east-1"
}

module "scp" {
  source      = "fizz/bedrock-model-deny/aws//modules/scp"
  policy_json = module.superseded.policy_json
  target_ids  = [data.aws_organizations_organization.this.roots[0].id]
}
```

An SCP does not reach the management account. There, create the policy with `modules/iam` and attach it to roles, groups or users. IAM Identity Center users sign in through `AWSReservedSSO_*` roles, which IAM protects from attachments, so reach them with `modules/permission-set`: it references the policy by name from each permission set, and `modules/iam` must create that policy in every account the permission set is assigned to.

## What the policy denies

- `bedrock:InvokeModel`, `InvokeModelWithResponseStream` and `CreateModelInvocationJob` on the exact foundation-model ARN of each listed version, and on its inference profiles (`us.`, `eu.`, `global.`, `us-gov.`).
- `bedrock-mantle:CreateInference` where `bedrock-mantle:Model` names the model. Mantle, the OpenAI-compatible endpoint, is its own IAM service with no model ARN, so an ARN deny alone leaves it open. `include_mantle = false` drops this statement.

IDs are exact on purpose. `anthropic.claude-opus-4*` would also deny Opus 4.1 through 4.8. Exact IDs also keep the document near 280 characters per model; an SCP holds 5,120 and `modules/scp` fails the plan before it grows past that.

## Run it on a schedule

Dates pass and prices change without a code change, so plan on a cadence. `examples/scheduled-plan` runs a weekly plan and opens an issue with `reasons` when the list changes.
## GovCloud

Lifecycle reads work with GovCloud credentials. The Price List API answers only from commercial endpoints: set `pricing_profile` to a commercial profile, save a `get-products` response to `price_list_file`, or set `max_cost_ratio = null`. Set `partition = "aws-us-gov"`.

## Requirements

Terraform >= 1.7, `python` 3.9+ and the AWS CLI on the machine that plans. Permissions: `bedrock:ListFoundationModels`, and `pricing:GetProducts` when the cost rule reads prices live.

`plan_policy_json` is that policy, built from your inputs: no `ListFoundationModels` with `models_file`, no `GetProducts` with `max_cost_ratio = null`, `price_list_file` or `pricing_profile`. Attach it to the role your CI plans with:

```hcl
resource "aws_iam_role_policy" "plan_reads" {
  role   = aws_iam_role.plan.name
  policy = module.superseded.plan_policy_json
}
```

The plan makes these calls, so the policy must be on the role before CI plans the module. Apply it once from an admin session with `-target=aws_iam_role_policy.plan_reads`: the output depends only on inputs, so a targeted plan does not run the classifier.
