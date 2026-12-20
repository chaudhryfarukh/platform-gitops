output "topic_arn" {
  description = "SNS topic for account-level alerts (budgets, backup jobs)."
  value       = aws_sns_topic.this.arn
}
