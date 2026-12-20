# vpc

Three-tier VPC: public subnets for load balancers and NAT, large private
subnets for EKS nodes and pods, and isolated database subnets with no route
out of the VPC.

Choices worth knowing about:

- Private subnets are /19s. The VPC CNI gives every pod a real VPC address
  (and with prefix delegation reserves /28 blocks), so small subnets run out
  long before the nodes do.
- `single_nat_gateway` trades AZ-independent egress for roughly two fewer NAT
  gateways. Staging uses it; prod does not, because ledgerflow's outbox
  delivers webhooks and an AZ outage should not stop delivery from the others.
- An S3 gateway endpoint is always created (it is free and keeps ECR layer
  downloads off NAT). Interface endpoints are not, see `docs/adr/0005-cost.md`.
- Flow logs go to a KMS-encrypted CloudWatch log group with one-minute
  aggregation.
- The default security group has every rule removed.

```hcl
module "vpc" {
  source = "../../modules/vpc"

  name               = "ledgerflow-prod"
  cidr               = "10.40.0.0/16"
  azs                = ["me-central-1a", "me-central-1b", "me-central-1c"]
  cluster_name       = "ledgerflow-prod"
  single_nat_gateway = false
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
| azs | Availability zones to spread subnets across. Three gives EKS and RDS Multi-AZ room to fail over. | `list(string)` | n/a | yes |
| cidr | VPC CIDR. Must be a /16: subnets are carved with fixed offsets (see locals in main.tf). | `string` | n/a | yes |
| cluster\_name | EKS cluster name, used for the subnet tags the AWS Load Balancer Controller discovers. | `string` | n/a | yes |
| flow\_log\_retention\_days | Retention for VPC flow logs in CloudWatch. | `number` | `365` | no |
| name | Name prefix for every resource in the VPC. | `string` | n/a | yes |
| single\_nat\_gateway | One shared NAT gateway instead of one per AZ. Cheaper, but an AZ outage takes out egress for the whole VPC. | `bool` | `false` | no |
| tags | Extra tags for resources in this module (provider default\_tags still apply). | `map(string)` | `{}` | no |

### Outputs

| Name | Description |
| ---- | ----------- |
| database\_subnet\_cidrs | CIDRs of the database subnets, for egress rules such as Kubernetes NetworkPolicy. |
| database\_subnet\_ids | Isolated subnets with no internet route (RDS). |
| nat\_public\_ips | Egress IPs, for allow-listing at webhook receivers. |
| private\_subnet\_ids | Private subnets with NAT egress (EKS nodes and pods). |
| public\_subnet\_ids | Public subnets (ALBs, NAT gateways). |
| vpc\_cidr | VPC CIDR block. |
| vpc\_id | VPC ID. |
<!-- END_TF_DOCS -->
