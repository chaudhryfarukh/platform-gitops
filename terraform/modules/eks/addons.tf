module "vpc_cni_irsa" {
  source = "../irsa"

  name                = "${var.name}-vpc-cni"
  oidc_provider_arn   = aws_iam_openid_connect_provider.this.arn
  service_accounts    = ["kube-system:aws-node"]
  managed_policy_arns = ["arn:${local.partition}:iam::aws:policy/AmazonEKS_CNI_Policy"]
  tags                = var.tags
}

module "ebs_csi_irsa" {
  source = "../irsa"

  name                = "${var.name}-ebs-csi"
  oidc_provider_arn   = aws_iam_openid_connect_provider.this.arn
  service_accounts    = ["kube-system:ebs-csi-controller-sa"]
  managed_policy_arns = ["arn:${local.partition}:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"]
  tags                = var.tags
}

# aws_eks_addon.addon_version and aws_eks_node_group.version are optional
# and computed: left unset, they keep the version they were created with,
# so raising kubernetes_version alone would upgrade the control plane and
# leave kube-proxy, the CNI and every kubelet a minor behind until someone
# noticed. Taking both from the cluster's version makes one apply move
# everything, in dependency order: control plane, vpc-cni and kube-proxy,
# node groups, then CoreDNS and the EBS CSI driver.
#
# The default version for the minor, not the newest: it is the one EKS has
# validated against that minor. AWS does move the default now and then, and
# the next plan shows that as an in-place add-on update.
data "aws_eks_addon_version" "this" {
  for_each = toset(["vpc-cni", "kube-proxy", "coredns", "aws-ebs-csi-driver"])

  addon_name         = each.key
  kubernetes_version = var.kubernetes_version
  most_recent        = false
}

resource "aws_eks_addon" "vpc_cni" {
  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = "vpc-cni"
  addon_version               = data.aws_eks_addon_version.this["vpc-cni"].version
  service_account_role_arn    = module.vpc_cni_irsa.role_arn
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  # enableNetworkPolicy turns on the eBPF agent that enforces NetworkPolicy;
  # without it the chart's policies are accepted and silently ignored.
  # Prefix delegation raises pods-per-node on Nitro instances well above the
  # ENI-based limit (29 on an m6i.large).
  configuration_values = jsonencode({
    enableNetworkPolicy = "true"
    env = {
      ENABLE_PREFIX_DELEGATION = "true"
      WARM_PREFIX_TARGET       = "1"
    }
  })

  tags = var.tags
}

resource "aws_eks_addon" "kube_proxy" {
  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = "kube-proxy"
  addon_version               = data.aws_eks_addon_version.this["kube-proxy"].version
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"
  tags                        = var.tags
}

# CoreDNS and the EBS CSI controller are Deployments; they need nodes to
# become healthy, otherwise the add-on create times out.
resource "aws_eks_addon" "coredns" {
  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = "coredns"
  addon_version               = data.aws_eks_addon_version.this["coredns"].version
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"
  tags                        = var.tags

  depends_on = [aws_eks_node_group.this]
}

resource "aws_eks_addon" "ebs_csi" {
  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = "aws-ebs-csi-driver"
  addon_version               = data.aws_eks_addon_version.this["aws-ebs-csi-driver"].version
  service_account_role_arn    = module.ebs_csi_irsa.role_arn
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"
  tags                        = var.tags

  # Prometheus and Alertmanager volumes are provisioned by the driver, not by
  # Terraform, and would otherwise be untagged.
  configuration_values = jsonencode({
    controller = {
      extraVolumeTags = local.propagated_tags
    }
  })

  depends_on = [aws_eks_node_group.this]
}
