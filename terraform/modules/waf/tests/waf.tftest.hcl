# Runs offline against a mocked AWS provider: checks rule order and the
# variables' validation, not what WAF does with the rules.

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "111111111111" }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_data "aws_region" {
    defaults = { region = "me-central-1" }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{}" }
  }
  mock_resource "aws_kms_key" {
    defaults = {
      arn    = "arn:aws:kms:me-central-1:111111111111:key/00000000-0000-0000-0000-000000000000"
      key_id = "00000000-0000-0000-0000-000000000000"
    }
  }
  mock_resource "aws_cloudwatch_log_group" {
    defaults = { arn = "arn:aws:logs:me-central-1:111111111111:log-group:aws-waf-logs-ledgerflow-test" }
  }
  mock_resource "aws_wafv2_web_acl" {
    defaults = { arn = "arn:aws:wafv2:me-central-1:111111111111:regional/webacl/ledgerflow-test/00000000-0000-0000-0000-000000000000" }
  }
}

variables {
  name = "ledgerflow-test"
}

run "rate_limit_first" {
  command = apply

  assert {
    condition     = [for r in sort([for r in aws_wafv2_web_acl.this.rule : format("%03d %s", r.priority, r.name)]) : split(" ", r)[1]] == ["rate-limit-per-ip", "aws-known-bad-inputs", "aws-common"]
    error_message = "The rate limit should be evaluated before the managed rule groups."
  }

  assert {
    condition     = one(one(one([for r in aws_wafv2_web_acl.this.rule : r if r.name == "rate-limit-per-ip"]).action[0].block[0].custom_response).response_header).value == "60"
    error_message = "Retry-After should match the rate limit window."
  }

  assert {
    condition     = startswith(aws_cloudwatch_log_group.this.name, "aws-waf-logs-")
    error_message = "WAF only delivers to log groups named aws-waf-logs-*."
  }
}

run "unsupported_window" {
  command = plan

  variables {
    rate_limit_window_seconds = 30
  }

  expect_failures = [var.rate_limit_window_seconds]
}
