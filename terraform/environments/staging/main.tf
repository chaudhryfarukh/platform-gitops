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
  environment = "staging"
  name        = "ledgerflow-${local.environment}"
  azs         = ["${var.region}a", "${var.region}b", "${var.region}c"]
}

module "vpc" {
  source = "../../modules/vpc"

  name         = local.name
  cidr         = "10.30.0.0/16"
  azs          = local.azs
  cluster_name = local.name

  # Staging accepts losing egress during an AZ outage to save two NAT gateways.
  single_nat_gateway      = true
  flow_log_retention_days = 365
}

module "eks" {
  source = "../../modules/eks"

  name                 = local.name
  kubernetes_version   = var.kubernetes_version
  node_release_version = var.node_release_version
  subnet_ids           = module.vpc.private_subnet_ids
  admin_role_arns      = var.admin_role_arns

  # Public endpoint so engineers can kubectl without the VPN; office/VPN
  # egress only.
  endpoint_public_access = true
  public_access_cidrs    = ["203.0.113.0/24"]
  deletion_protection    = false
  log_retention_days     = 365

  node_groups = {
    general = {
      # Several interchangeable types so a Spot shortage in one pool does not
      # leave the group empty.
      instance_types = ["m6i.large", "m5.large", "m5d.large"]
      capacity_type  = "SPOT"
      min_size       = 2
      max_size       = 4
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
  instance_class = "db.t4g.medium"
  multi_az       = false

  allocated_storage_gb     = 20
  max_allocated_storage_gb = 100
  backup_retention_days    = 7
  deletion_protection      = false
  apply_immediately        = true

  backup_replica_region = var.dr_region

  allowed_security_groups = {
    eks-cluster = module.eks.cluster_security_group_id
  }
}

module "secrets" {
  source = "../../modules/secrets"

  name                 = local.name
  recovery_window_days = 7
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
