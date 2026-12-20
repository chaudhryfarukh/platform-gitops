data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
data "aws_region" "current" {}
data "aws_default_tags" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition
  copy       = var.copy_region != null

  # Recovery points do not inherit provider default_tags. Without them the
  # backup storage line of the bill has no Project/Environment/CostCenter.
  recovery_point_tags = merge(data.aws_default_tags.current.tags, var.tags)

  rules = {
    daily = {
      schedule       = var.daily_schedule
      retention_days = var.daily_retention_days
    }
    monthly = {
      schedule       = var.monthly_schedule
      retention_days = var.monthly_retention_days
    }
  }
  max_retention_days = max(var.daily_retention_days, var.monthly_retention_days)
}

data "aws_iam_policy_document" "key" {
  #checkov:skip=CKV_AWS_109:Key policies must name the key itself as "*"; access is scoped by principal.
  #checkov:skip=CKV_AWS_111:Same as above: "*" in a key policy means "this key".
  #checkov:skip=CKV_AWS_356:Same as above: "*" in a key policy means "this key".
  statement {
    sid       = "AccountAdmin"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:${local.partition}:iam::${local.account_id}:root"]
    }
  }
}

# RDS recovery points in the home region keep the database's own key; the
# vault key encrypts the vault and resource types AWS Backup fully manages.
resource "aws_kms_key" "vault" {
  description             = "${var.name} AWS Backup vault"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.key.json
  tags                    = var.tags
}

resource "aws_kms_alias" "vault" {
  name          = "alias/${var.name}-backup"
  target_key_id = aws_kms_key.vault.key_id
}

resource "aws_backup_vault" "this" {
  name        = var.name
  kms_key_arn = aws_kms_key.vault.arn
  tags        = var.tags
}

# Governance mode: recovery points cannot be deleted or shortened below the
# minimum, except by principals allowed backup:DeleteBackupVaultLockConfiguration.
# Compliance mode cannot be undone after its grace period, by anyone,
# including AWS support; that is a decision for whoever owns the retention
# requirement, not a module default.
resource "aws_backup_vault_lock_configuration" "this" {
  backup_vault_name  = aws_backup_vault.this.name
  min_retention_days = var.lock_min_retention_days
  max_retention_days = local.max_retention_days
}

# Copies in the recovery region are re-encrypted with a key that lives there,
# so they stay usable if the home region, and its keys, are unreachable.
resource "aws_kms_key" "copy" {
  count = local.copy ? 1 : 0

  region                  = var.copy_region
  description             = "${var.name} AWS Backup copies from ${data.aws_region.current.region}"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.key.json
  tags                    = var.tags
}

resource "aws_kms_alias" "copy" {
  count = local.copy ? 1 : 0

  region        = var.copy_region
  name          = "alias/${var.name}-backup-copy"
  target_key_id = aws_kms_key.copy[0].key_id
}

resource "aws_backup_vault" "copy" {
  count = local.copy ? 1 : 0

  region      = var.copy_region
  name        = "${var.name}-copy"
  kms_key_arn = aws_kms_key.copy[0].arn
  tags        = var.tags
}

resource "aws_backup_vault_lock_configuration" "copy" {
  count = local.copy ? 1 : 0

  region             = var.copy_region
  backup_vault_name  = aws_backup_vault.copy[0].name
  min_retention_days = var.lock_min_retention_days
  max_retention_days = local.max_retention_days
}

resource "aws_backup_plan" "this" {
  name = var.name

  dynamic "rule" {
    for_each = local.rules

    content {
      rule_name         = rule.key
      target_vault_name = aws_backup_vault.this.name
      schedule          = rule.value.schedule
      # Minutes. A job that cannot start within the hour expires (and
      # alerts) instead of drifting towards the RDS backup window.
      start_window      = 60
      completion_window = 360

      recovery_point_tags = merge(local.recovery_point_tags, { BackupRule = rule.key })

      lifecycle {
        delete_after = rule.value.retention_days
      }

      dynamic "copy_action" {
        for_each = local.copy ? [rule.value.retention_days] : []

        content {
          destination_vault_arn = aws_backup_vault.copy[0].arn

          lifecycle {
            delete_after = copy_action.value
          }
        }
      }
    }
  }

  tags = var.tags
}

data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["backup.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "backup" {
  name               = "${var.name}-backup"
  assume_role_policy = data.aws_iam_policy_document.assume.json
  tags               = var.tags
}

resource "aws_iam_role_policy_attachment" "backup" {
  for_each = toset(["AWSBackupServiceRolePolicyForBackup", "AWSBackupServiceRolePolicyForRestores"])

  role       = aws_iam_role.backup.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/service-role/${each.value}"
}

resource "aws_backup_selection" "this" {
  name         = var.name
  plan_id      = aws_backup_plan.this.id
  iam_role_arn = aws_iam_role.backup.arn
  resources    = var.resource_arns
}

# Failures only. Vault notifications cannot filter by state, and a daily
# "backup completed" mail trains people to ignore the topic.
resource "aws_cloudwatch_event_rule" "failed" {
  name        = "${var.name}-backup-failed"
  description = "AWS Backup and copy jobs that did not complete"
  event_pattern = jsonencode({
    source        = ["aws.backup"]
    "detail-type" = ["Backup Job State Change", "Copy Job State Change"]
    detail = {
      state = ["FAILED", "ABORTED", "EXPIRED", "PARTIAL"]
    }
  })
  tags = var.tags
}

resource "aws_cloudwatch_event_target" "failed" {
  rule = aws_cloudwatch_event_rule.failed.name
  arn  = var.sns_topic_arn
}
