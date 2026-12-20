account_id         = "318745902163"
region             = "me-central-1"
kubernetes_version = "1.35"
github_repository  = "chaudhryfarukh/platform-gitops"

admin_role_arns = [
  "arn:aws:iam::318745902163:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_PlatformAdmin_4c8e1a92f05b3d67",
]

# A little above the estimate in docs/adr/0005-cost.md; revisit after the
# first few real bills.
monthly_budget_usd    = 400
alert_email_endpoints = ["platform-alerts@ledgerflow.example.com"]

# Staging is seeded with test data only, so copying it out of the region
# raises no residency question. It replicates now and is where cross-region
# restores get rehearsed. If staging ever receives customer data, remove this.
dr_region = "eu-west-2"
