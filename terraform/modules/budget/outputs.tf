output "name" {
  description = "Budget name, as shown in the Billing console."
  value       = aws_budgets_budget.monthly.name
}
