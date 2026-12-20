account_id         = "222222222222"
region             = "us-east-1"
kubernetes_version = "1.35"
github_repository  = "OWNER/platform-gitops"

admin_role_arns = [
  "arn:aws:iam::222222222222:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_PlatformAdmin_0000000000000000",
  "arn:aws:iam::222222222222:role/break-glass",
]
