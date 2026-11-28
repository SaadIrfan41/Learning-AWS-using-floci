# Inputs for the security module.

variable "name" {
  description = "Prefix for role (and later security group) names"
  type        = string
}

variable "attachments_bucket_arn" {
  description = "ARN of the attachments bucket the backend may read and write (from the storage module)"
  type        = string
}

variable "vpc_id" {
  description = "VPC the security groups belong to (from the network module)"
  type        = string
}

variable "backend_port" {
  description = "Port the backend API listens on"
  type        = number
  default     = 8000
}

variable "db_allow_backend" {
  description = "Step 9 test switch: false removes the backend -> database rule"
  type        = bool
  default     = true
}

variable "allow_role_testing" {
  description = "LAB ONLY: let identities in this account assume the task roles, to test their permissions with the CLI"
  type        = bool
  default     = false
}

variable "ssm_parameter_prefix" {
  description = "SSM Parameter Store path the app's settings live under, with leading and trailing slash"
  type        = string
  default     = "/todo/"

  validation {
    condition     = startswith(var.ssm_parameter_prefix, "/") && endswith(var.ssm_parameter_prefix, "/")
    error_message = "The prefix must start and end with \"/\", e.g. \"/todo/\"."
  }
}
