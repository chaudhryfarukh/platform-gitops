# eks

EKS control plane, managed node groups and the core add-ons (VPC CNI,
kube-proxy, CoreDNS, EBS CSI) with IRSA. Everything above that layer (load
balancer controller, External Secrets, monitoring) is installed by Argo CD
from `gitops/`, so this module only has to change when the cluster itself
changes.

- Authentication uses EKS access entries (`authentication_mode = "API"`);
  there is no aws-auth ConfigMap and the creating principal gets no implicit
  admin. Admins are listed explicitly in `admin_role_arns`.
- Kubernetes Secrets are envelope-encrypted with a customer managed key.
- All five control plane log types go to a log group the module creates, so
  retention and encryption are ours rather than the defaults.
- `upgrade_policy.support_type = "STANDARD"`: when a version leaves standard
  support the cluster is upgraded instead of quietly moving to extended
  support pricing.
- Nodes use IMDSv2 with a hop limit of 1, which keeps pods off the node's
  instance profile. The CNI and EBS CSI permissions live on IRSA roles rather
  than on the node role for the same reason.
- The VPC CNI add-on enables the network policy agent; without it the
  chart's NetworkPolicy objects would be accepted and ignored.
- Instances and root volumes launched by the node groups, and volumes the
  EBS CSI driver provisions, carry the provider's `default_tags`, which AWS
  would otherwise not apply to them.
- Node groups and add-ons take their versions from `kubernetes_version`
  (add-ons get the EKS default for that minor), so one apply upgrades the
  control plane, then kube-proxy and the CNI, then the nodes, then CoreDNS
  and the EBS CSI driver. Do not update add-ons from the console: the next
  apply would try to move them back, and EKS refuses add-on downgrades.
- `node_release_version` pins the EKS-optimized AMI release. Raising it is
  how nodes move to a patched AMI: EKS replaces up to a third of each group
  at a time (`update_config`), draining nodes within PodDisruptionBudgets,
  and fails the update rather than force-evicting if a pod cannot leave
  within 15 minutes. It must belong to `kubernetes_version`'s minor, so an
  upgrade changes both or sets it back to null.
- Node group `desired_size` is ignored after creation, leaving room for a
  node autoscaler (not yet installed, see the roadmap).

```hcl
module "eks" {
  source = "../../modules/eks"

  name               = "ledgerflow-prod"
  kubernetes_version = "1.35"
  subnet_ids         = module.vpc.private_subnet_ids
  admin_role_arns    = ["arn:aws:iam::604197385521:role/break-glass"]

  node_groups = {
    general = {
      instance_types = ["m6i.large"]
      min_size       = 3
      max_size       = 6
      desired_size   = 3
    }
  }
}
```

<!-- BEGIN_TF_DOCS -->
### Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.10 |
| aws | >= 6.0, < 7.0 |

### Providers

| Name | Version |
| ---- | ------- |
| aws | >= 6.0, < 7.0 |

### Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| admin\_role\_arns | IAM roles (SSO permission sets, break-glass) granted cluster-admin through EKS access entries. | `list(string)` | `[]` | no |
| deletion\_protection | Block cluster deletion at the API level. | `bool` | `true` | no |
| endpoint\_public\_access | Expose the API server endpoint publicly (restricted by public\_access\_cidrs). The private endpoint is always on. | `bool` | `false` | no |
| kubernetes\_version | EKS control plane version. Node groups and the core add-ons follow it in the same apply. | `string` | n/a | yes |
| log\_retention\_days | Retention for control plane logs. | `number` | `365` | no |
| name | Cluster name. | `string` | n/a | yes |
| node\_groups | Managed node groups keyed by name. | <pre>map(object({<br/>    instance_types = list(string)<br/>    capacity_type  = optional(string, "ON_DEMAND")<br/>    min_size       = number<br/>    max_size       = number<br/>    desired_size   = number<br/>    disk_size_gb   = optional(number, 50)<br/>    labels         = optional(map(string), {})<br/>  }))</pre> | n/a | yes |
| node\_release\_version | EKS-optimized AL2023 AMI release for all node groups, such as "1.35.2-20261210". null leaves the groups on the release they run (the newest one when they were created or last upgraded). Changing it replaces the nodes a third at a time. | `string` | `null` | no |
| public\_access\_cidrs | CIDRs allowed to reach the public API endpoint. Ignored when endpoint\_public\_access is false. | `list(string)` | `[]` | no |
| subnet\_ids | Private subnets for the control plane ENIs and the node groups. | `list(string)` | n/a | yes |
| tags | Extra tags for resources in this module. | `map(string)` | `{}` | no |

### Outputs

| Name | Description |
| ---- | ----------- |
| cluster\_certificate\_authority\_data | Base64 CA bundle for the API server. |
| cluster\_endpoint | API server endpoint. |
| cluster\_name | EKS cluster name. |
| cluster\_security\_group\_id | EKS-managed security group attached to the control plane and every managed node. |
| node\_role\_arn | IAM role used by managed nodes. |
| oidc\_provider\_arn | IAM OIDC provider ARN, input for IRSA roles. |
<!-- END_TF_DOCS -->
