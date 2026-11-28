# Values for the local environment (the network layout from the course plan, Section 4).

name     = "todo"
vpc_cidr = "10.0.0.0/16"

# Two Availability Zones (a and b) so the ALB can span two zones, as AWS requires.
subnets = {
  "public-a" = { cidr = "10.0.1.0/24", az = "us-east-1a", tier = "public" } # ALB, NAT gateway
  "public-b" = { cidr = "10.0.2.0/24", az = "us-east-1b", tier = "public" } # ALB
  "app-a"    = { cidr = "10.0.11.0/24", az = "us-east-1a", tier = "app" }   # frontend, backend
  "app-b"    = { cidr = "10.0.12.0/24", az = "us-east-1b", tier = "app" }   # frontend, backend
  "db-a"     = { cidr = "10.0.21.0/24", az = "us-east-1a", tier = "db" }    # Postgres
  "db-b"     = { cidr = "10.0.22.0/24", az = "us-east-1b", tier = "db" }    # reserved (standby / RDS subnet group)
}

nat_subnet = "public-a"

# Image tag of the todo app in ECR (Step 10 pushes it). 1.0.0-rc1 is the test build of 2026-11-29.
app_version = "1.0.0-rc1"
