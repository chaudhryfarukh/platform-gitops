output "vpc_id" {
  description = "VPC ID."
  value       = aws_vpc.this.id
}

output "vpc_cidr" {
  description = "VPC CIDR block."
  value       = aws_vpc.this.cidr_block
}

output "public_subnet_ids" {
  description = "Public subnets (ALBs, NAT gateways)."
  value       = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  description = "Private subnets with NAT egress (EKS nodes and pods)."
  value       = aws_subnet.private[*].id
}

output "database_subnet_ids" {
  description = "Isolated subnets with no internet route (RDS)."
  value       = aws_subnet.database[*].id
}

output "database_subnet_cidrs" {
  description = "CIDRs of the database subnets, for egress rules such as Kubernetes NetworkPolicy."
  value       = aws_subnet.database[*].cidr_block
}

output "nat_public_ips" {
  description = "Egress IPs, for allow-listing at webhook receivers."
  value       = aws_eip.nat[*].public_ip
}
