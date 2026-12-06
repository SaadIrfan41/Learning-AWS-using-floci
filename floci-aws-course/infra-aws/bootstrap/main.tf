# Bootstrap: the S3 bucket that holds the Terraform state of the todo app on real AWS.
# Run once per AWS account. This folder keeps its own small state on your laptop, because the
# bucket can't hold the state of the code that creates it.

terraform {
  required_version = "~> 1.17.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.74.0"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "todo"
      ManagedBy = "terraform"
    }
  }
}

variable "region" {
  description = "AWS region for the state bucket"
  type        = string
  default     = "us-east-1"
}

# Who am I? Gives the 12-digit account ID, used to make the bucket name unique worldwide.
data "aws_caller_identity" "current" {}

resource "aws_s3_bucket" "state" {
  bucket = "todo-tfstate-${data.aws_caller_identity.current.account_id}"

  # The state must outlive any mistake: `terraform destroy` here stops with an error.
  lifecycle {
    prevent_destroy = true
  }
}

# Keep every old version of the state, so a broken state can be rolled back.
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

# Encrypt the state at rest (it can contain sensitive values).
resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Nobody outside the account may ever read it.
resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

output "state_bucket" {
  description = "Put this name in app/backend.tf"
  value       = aws_s3_bucket.state.bucket
}
