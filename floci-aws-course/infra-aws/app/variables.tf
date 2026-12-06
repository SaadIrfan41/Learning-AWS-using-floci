variable "region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "us-east-1"
}

variable "name" {
  description = "Prefix for every resource name"
  type        = string
  default     = "todo"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}$", var.name))
    error_message = "name must be 2-21 characters: lowercase letters, digits and dashes, starting with a letter."
  }
}

variable "app_version" {
  description = "Image tag of the todo app in ECR"
  type        = string
  default     = "1.0.0"
}

variable "instance_type" {
  description = "EC2 instance type for the frontend and backend servers. The app images are x86_64 (amd64)."
  type        = string
  default     = "t3.micro"
}

variable "db_instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t4g.micro"
}

variable "secrets_version" {
  description = "Change this number to create new random passwords for the database and the app"
  type        = number
  default     = 1
}
