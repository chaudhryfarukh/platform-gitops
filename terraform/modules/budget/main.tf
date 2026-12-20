# Whole-account budget: each environment has an account of its own, so no
# cost filter is needed and nothing new escapes it.
resource "aws_budgets_budget" "monthly" {
  name         = "${var.name}-monthly"
  budget_type  = "COST"
  limit_amount = format("%.2f", var.monthly_limit_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  # Credits and refunds would hide real spend until they run out.
  cost_types {
    include_credit = false
    include_refund = false
  }

  # 80% actual is the early warning; 100% forecasted catches a new cost line
  # early in the month; 100% actual means the estimate in ADR 0005 is wrong.
  dynamic "notification" {
    for_each = {
      actual-80      = { type = "ACTUAL", threshold = 80 }
      actual-100     = { type = "ACTUAL", threshold = 100 }
      forecasted-100 = { type = "FORECASTED", threshold = 100 }
    }

    content {
      notification_type         = notification.value.type
      comparison_operator       = "GREATER_THAN"
      threshold                 = notification.value.threshold
      threshold_type            = "PERCENTAGE"
      subscriber_sns_topic_arns = [var.sns_topic_arn]
    }
  }

  tags = var.tags
}
