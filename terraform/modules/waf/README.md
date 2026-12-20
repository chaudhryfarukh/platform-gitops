# waf

A regional WAF web ACL for the ledgerflow ALB. The AWS Load Balancer
Controller attaches it through the
`alb.ingress.kubernetes.io/wafv2-acl-arn` annotation on the Ingress; this
module only creates it.

Rules, in evaluation order:

1. **Rate limit per source IP**: more than `rate_limit` requests in
   `rate_limit_window_seconds` gets a 429 with `Retry-After` and a JSON body
   in ledgerflow's error format, until the rate drops. The default, 1200 a
   minute, is 20 requests a second from one address. The ALB is internal, so
   callers are services inside the VPC or connected networks, and a client
   above that is more often a retry loop than real demand. It is a starting
   point; the `<name>-rate-limit-per-ip` metric shows how close real clients
   get.
2. **AWSManagedRulesKnownBadInputsRuleSet**: request patterns tied to known
   exploits, Log4Shell among them.
3. **AWSManagedRulesCommonRuleSet**, with `SizeRestrictions_BODY` set to
   count: WAF only sees the first 8 KB of a body on an ALB, while ledgerflow
   accepts up to 64 KB and rejects anything larger with its own 413.

`AWSManagedRulesAmazonIpReputationList` is left out on purpose: it matches
public source addresses, and an internal ALB only sees private ones. Add it
if the ALB is ever made internet-facing.

Only blocked and counted requests are logged, to `aws-waf-logs-<name>`,
encrypted with a key of this module's, with the `authorization` header
redacted: it carries ledgerflow API keys. Nothing alerts on WAF activity yet; Prometheus does not see these
metrics.

```hcl
module "waf" {
  source = "../../modules/waf"

  name = "ledgerflow-prod"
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
| log\_retention\_days | Retention for the WAF log group. | `number` | `365` | no |
| name | Name of the web ACL and prefix for its log group, key and metrics. | `string` | n/a | yes |
| rate\_limit | Requests one source IP may send per window before WAF answers 429 until its rate drops. | `number` | `1200` | no |
| rate\_limit\_window\_seconds | Window over which the rate limit is counted; also sent back as Retry-After. | `number` | `60` | no |
| tags | Extra tags for resources in this module. | `map(string)` | `{}` | no |

### Outputs

| Name | Description |
| ---- | ----------- |
| log\_group\_name | CloudWatch log group with blocked and counted requests. |
| web\_acl\_arn | Web ACL ARN for the alb.ingress.kubernetes.io/wafv2-acl-arn annotation. |
<!-- END_TF_DOCS -->
