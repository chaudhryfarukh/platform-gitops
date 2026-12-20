output "web_acl_arn" {
  description = "Web ACL ARN for the alb.ingress.kubernetes.io/wafv2-acl-arn annotation."
  value       = aws_wafv2_web_acl.this.arn
}

output "log_group_name" {
  description = "CloudWatch log group with blocked and counted requests."
  value       = aws_cloudwatch_log_group.this.name
}
