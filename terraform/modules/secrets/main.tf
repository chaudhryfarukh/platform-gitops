data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

resource "aws_kms_key" "secrets" {
  description         = "${var.name} application secrets"
  enable_key_rotation = true
  policy              = data.aws_iam_policy_document.key.json
  tags                = var.tags
}

resource "aws_kms_alias" "secrets" {
  name          = "alias/${var.name}-secrets"
  target_key_id = aws_kms_key.secrets.key_id
}

data "aws_iam_policy_document" "key" {
  #checkov:skip=CKV_AWS_109:Key policies must name the key itself as "*"; access is scoped by principal.
  #checkov:skip=CKV_AWS_111:Same as above: "*" in a key policy means "this key".
  #checkov:skip=CKV_AWS_356:Same as above: "*" in a key policy means "this key".
  # Delegate to IAM: readers get kms:Decrypt in their own role policy, scoped
  # with kms:ViaService so the key is only usable through Secrets Manager.
  statement {
    sid       = "AccountAdmin"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }
}

resource "aws_secretsmanager_secret" "this" {
  #checkov:skip=CKV2_AWS_57:Values are shared with third parties (webhook receivers, Slack) and rotated by runbook, not by a Lambda. Database credentials are rotated by RDS itself.
  for_each = var.secrets

  name                    = each.key
  description             = each.value
  kms_key_id              = aws_kms_key.secrets.arn
  recovery_window_in_days = var.recovery_window_days
  tags                    = var.tags
}
