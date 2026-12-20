# Runs offline against a mocked AWS provider: checks the module's own logic
# (copy on and off, retention, tags, validation), not AWS behaviour.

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
  mock_data "aws_default_tags" {
    defaults = { tags = { Project = "ledgerflow", CostCenter = "payments" } }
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
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::111111111111:role/ledgerflow-test-backup" }
  }
  mock_resource "aws_backup_vault" {
    defaults = { arn = "arn:aws:backup:eu-west-2:111111111111:backup-vault:ledgerflow-test-copy" }
  }
}

variables {
  name          = "ledgerflow-test"
  resource_arns = ["arn:aws:rds:me-central-1:111111111111:db:ledgerflow-test"]
  sns_topic_arn = "arn:aws:sns:me-central-1:111111111111:ledgerflow-test-alerts"
}

run "home_region_only" {
  command = apply

  assert {
    condition     = length(aws_backup_vault.copy) == 0 && length(aws_kms_key.copy) == 0
    error_message = "Nothing should be created in another region without copy_region."
  }

  assert {
    condition     = alltrue([for r in aws_backup_plan.this.rule : length(r.copy_action) == 0])
    error_message = "No rule should copy without copy_region."
  }

  assert {
    condition     = toset([for r in aws_backup_plan.this.rule : r.rule_name]) == toset(["daily", "monthly"])
    error_message = "The plan should have a daily and a monthly rule."
  }

  assert {
    condition     = aws_backup_vault_lock_configuration.this.max_retention_days == 365
    error_message = "The vault lock maximum should match the longest rule."
  }
}

run "copies_to_recovery_region" {
  command = apply

  variables {
    copy_region = "eu-west-2"
  }

  assert {
    condition     = aws_backup_vault.copy[0].region == "eu-west-2" && aws_kms_key.copy[0].region == "eu-west-2"
    error_message = "The copy vault and its key belong in copy_region."
  }

  assert {
    condition = alltrue([
      for r in aws_backup_plan.this.rule :
      length(r.copy_action) == 1 && one(r.copy_action).lifecycle[0].delete_after == one(r.lifecycle).delete_after
    ])
    error_message = "Every rule should copy, keeping copies as long as the originals."
  }

  assert {
    condition = alltrue([
      for r in aws_backup_plan.this.rule :
      r.recovery_point_tags["CostCenter"] == "payments" && r.recovery_point_tags["BackupRule"] == r.rule_name
    ])
    error_message = "Recovery points should carry the default tags and their rule."
  }
}

run "lock_longer_than_a_rule" {
  command = plan

  variables {
    daily_retention_days    = 5
    lock_min_retention_days = 7
  }

  expect_failures = [var.lock_min_retention_days]
}
