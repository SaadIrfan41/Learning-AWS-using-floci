# Values other modules need (security groups, ECS services, the ALB, ...).

output "vpc_id" {
  description = "ID of the VPC"
  value       = aws_vpc.this.id
}

output "vpc_cidr" {
  description = "IP range of the VPC"
  value       = aws_vpc.this.cidr_block
}

output "subnet_ids" {
  description = "Every subnet ID, keyed by name (public-a, app-a, db-a, ...)"
  value       = { for k, s in aws_subnet.this : k => s.id }
}

output "public_subnet_ids" {
  description = "Subnets for the ALB"
  value       = [for k in sort(keys(local.public_subnets)) : aws_subnet.this[k].id]
}

output "app_subnet_ids" {
  description = "Subnets for the frontend and backend tasks"
  value       = [for k, s in var.subnets : aws_subnet.this[k].id if s.tier == "app"]
}

output "db_subnet_ids" {
  description = "Subnets for the database"
  value       = [for k, s in var.subnets : aws_subnet.this[k].id if s.tier == "db"]
}

output "db_nacl_id" {
  description = "ID of the database subnets' network ACL"
  value       = aws_network_acl.db.id
}

output "nat_gateway_id" {
  description = "ID of the NAT gateway"
  value       = aws_nat_gateway.this.id
}
