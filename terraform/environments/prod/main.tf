provider "aws" {
  region              = var.region
  allowed_account_ids = [var.account_id]

  default_tags {
    tags = {
      Project     = "ledgerflow"
      Environment = local.environment
      ManagedBy   = "terraform"
      Repository  = var.github_repository
      CostCenter  = "payments"
    }
  }
}

locals {
  environment = "prod"
  name        = "ledgerflow-${local.environment}"
  azs         = ["${var.region}a", "${var.region}b", "${var.region}c"]
}

module "vpc" {
  source = "../../modules/vpc"

  name         = local.name
  cidr         = "10.40.0.0/16"
  azs          = local.azs
  cluster_name = local.name

  # One NAT per AZ: an AZ failure must not cut webhook delivery in the others.
  single_nat_gateway      = false
  flow_log_retention_days = 365
}

module "eks" {
  source = "../../modules/eks"

  name                 = local.name
  kubernetes_version   = var.kubernetes_version
  node_release_version = var.node_release_version
  subnet_ids           = module.vpc.private_subnet_ids
  admin_role_arns      = var.admin_role_arns

  # Reached from inside the VPC only (SSM port forward or the VPN).
  endpoint_public_access = false
  deletion_protection    = true
  log_retention_days     = 365

  node_groups = {
    general = {
      instance_types = ["m6i.large"]
      min_size       = 3
      max_size       = 6
      desired_size   = 3
    }
  }
}

module "rds" {
  source = "../../modules/rds-postgres"

  name           = local.name
  vpc_id         = module.vpc.vpc_id
  subnet_ids     = module.vpc.database_subnet_ids
  engine_version = "16"
  instance_class = "db.m6g.large"
  multi_az       = true

  allocated_storage_gb     = 100
  max_allocated_storage_gb = 500
  backup_retention_days    = 35
  deletion_protection      = true

  backup_replica_region = var.dr_region

  allowed_security_groups = {
    eks-cluster = module.eks.cluster_security_group_id
  }
}

module "secrets" {
  source = "../../modules/secrets"

  name = local.name
  secrets = {
    "ledgerflow/${local.environment}/webhook"     = "HMAC key ledgerflow signs outgoing webhooks with (key: secret)"
    "platform/${local.environment}/grafana-admin" = "Grafana admin login (keys: user, password)"
    "platform/${local.environment}/alertmanager"  = "Alertmanager receiver credentials (keys: slack_webhook_url, pagerduty_routing_key)"
  }
}

module "ledgerflow_secrets_irsa" {
  source = "../../modules/irsa"

  name              = "${local.name}-app-secrets"
  oidc_provider_arn = module.eks.oidc_provider_arn
  service_accounts  = ["ledgerflow:ledgerflow-secrets"]
  inline_policies = {
    read-secrets = data.aws_iam_policy_document.ledgerflow_secrets.json
  }
}

module "platform_secrets_irsa" {
  source = "../../modules/irsa"

  name              = "${local.name}-platform-secrets"
  oidc_provider_arn = module.eks.oidc_provider_arn
  service_accounts  = ["external-secrets:platform-secrets"]
  inline_policies = {
    read-secrets = data.aws_iam_policy_document.platform_secrets.json
  }
}

module "lb_controller_irsa" {
  source = "../../modules/irsa"

  name              = "${local.name}-aws-load-balancer-controller"
  oidc_provider_arn = module.eks.oidc_provider_arn
  service_accounts  = ["kube-system:aws-load-balancer-controller"]
  inline_policies = {
    aws-load-balancer-controller = file("${path.module}/../../policies/aws-load-balancer-controller.json")
  }
}

module "notifications" {
  source = "../../modules/notifications"

  name            = local.name
  email_endpoints = var.alert_email_endpoints
}

module "budget" {
  source = "../../modules/budget"

  name              = local.name
  monthly_limit_usd = var.monthly_budget_usd
  sns_topic_arn     = module.notifications.topic_arn
}

module "backup" {
  source = "../../modules/backup"

  name          = local.name
  resource_arns = [module.rds.arn]
  copy_region   = var.dr_region
  sns_topic_arn = module.notifications.topic_arn
}

module "waf" {
  source = "../../modules/waf"

  name = local.name
}
