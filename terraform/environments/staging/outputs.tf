# Everything the GitOps side needs after an apply. These values go into
# gitops/root/values-<env>.yaml and charts/ledgerflow/values-<env>.yaml.

output "cluster_name" {
  description = "EKS cluster name (aws eks update-kubeconfig --name ...)."
  value       = module.eks.cluster_name
}

output "vpc_id" {
  description = "VPC ID, for the AWS Load Balancer Controller."
  value       = module.vpc.vpc_id
}

output "database_host" {
  description = "RDS endpoint hostname."
  value       = module.rds.address
}

output "database_master_secret_arn" {
  description = "RDS-managed secret that ExternalSecret turns into DATABASE_URL."
  value       = module.rds.master_user_secret_arn
}

output "database_subnet_cidrs" {
  description = "Allowed egress CIDRs for the ledgerflow NetworkPolicy."
  value       = module.vpc.database_subnet_cidrs
}

output "nat_public_ips" {
  description = "Egress IPs to hand to webhook receivers for allow-listing."
  value       = module.vpc.nat_public_ips
}

output "irsa_role_arns" {
  description = "Service account role ARNs for the Helm values."
  value = {
    ledgerflow_secrets     = module.ledgerflow_secrets_irsa.role_arn
    platform_secrets       = module.platform_secrets_irsa.role_arn
    aws_load_balancer_ctrl = module.lb_controller_irsa.role_arn
  }
}

output "alerts_topic_arn" {
  description = "SNS topic for budget and backup alerts; subscribe the on-call integration here."
  value       = module.notifications.topic_arn
}

output "database_backup_replica_arn" {
  description = "Replicated automated backups in dr_region, the source for a cross-region point-in-time restore."
  value       = module.rds.backup_replica_arn
}

output "backup_vault_name" {
  description = "AWS Backup vault holding the daily and monthly recovery points."
  value       = module.backup.vault_name
}

output "waf_web_acl_arn" {
  description = "Web ACL for the ledgerflow Ingress (alb.ingress.kubernetes.io/wafv2-acl-arn)."
  value       = module.waf.web_acl_arn
}
