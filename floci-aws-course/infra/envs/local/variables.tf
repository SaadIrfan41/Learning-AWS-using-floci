# Inputs for the local environment. Values are set in terraform.tfvars.

variable "name" {
  description = "Prefix for resource names"
  type        = string
}

variable "vpc_cidr" {
  description = "IP range of the VPC"
  type        = string
}

variable "subnets" {
  description = "Subnets to create (see modules/network/variables.tf)"
  type = map(object({
    cidr = string
    az   = string
    tier = string
  }))
}

variable "nacl_db_deny_test" {
  description = "Step 6 test: add a DENY for Postgres from the app subnets to the db NACL"
  type        = bool
  default     = false
}

variable "db_allow_backend" {
  description = "Step 9 test: false removes the backend -> database security group rule"
  type        = bool
  default     = true
}

variable "nat_subnet" {
  description = "Public subnet that holds the NAT gateway"
  type        = string
}

variable "ecr_keep_images" {
  description = "Step 10: how many newest images each ECR repository keeps"
  type        = number
  default     = 10
}

variable "db_password_version" {
  description = "Step 11: increase by 1 to rotate the database password"
  type        = number
  default     = 1
}

variable "ec2_lab_enabled" {
  description = "Step 9b: create the EC2 lab instance"
  type        = bool
  default     = false
}

variable "ec2_lab_allow_http_out" {
  description = "Step 9b exercise 1: allow HTTP (80) out from the lab instance"
  type        = bool
  default     = false
}

variable "ec2_lab_allow_db_out" {
  description = "Step 9b exercise 2: allow Postgres (5432) out from the lab instance to sg-db"
  type        = bool
  default     = false
}

variable "ec2_lab_db_allows_lab" {
  description = "Step 9b exercise 2: let sg-db accept 5432 from the lab instance (works on AWS, not on Floci 2.5.0)"
  type        = bool
  default     = false
}

variable "app_version" {
  description = "Steps 12-13: image tag of the backend and frontend in ECR"
  type        = string
}

variable "backend_count" {
  description = "Step 12: number of backend tasks"
  type        = number
  default     = 1
}

variable "frontend_count" {
  description = "Step 13: number of frontend tasks"
  type        = number
  default     = 1
}
