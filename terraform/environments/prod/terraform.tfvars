account_id         = "604197385521"
region             = "me-central-1"
kubernetes_version = "1.35"
github_repository  = "chaudhryfarukh/platform-gitops"

admin_role_arns = [
  "arn:aws:iam::604197385521:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_PlatformAdmin_9d27b6e03a1f58c4",
  "arn:aws:iam::604197385521:role/break-glass",
]

# A little above the estimate in docs/adr/0005-cost.md; revisit after the
# first few real bills.
monthly_budget_usd    = 1000
alert_email_endpoints = ["platform-alerts@ledgerflow.example.com"]
