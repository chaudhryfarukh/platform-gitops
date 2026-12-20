output "state_bucket" {
  description = "Bucket for the environment's backend block."
  value       = aws_s3_bucket.state.bucket
}

output "plan_role_arn" {
  description = "Role the pull request workflow assumes for terraform plan."
  value       = aws_iam_role.plan.arn
}

output "apply_role_arn" {
  description = "Role the main-branch workflow assumes for terraform apply."
  value       = aws_iam_role.apply.arn
}
