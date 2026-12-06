# Terraform and provider versions, and the AWS provider itself.
# There are no endpoints and no keys here: on real AWS the provider uses the credentials of your
# AWS CLI profile (`aws login` or `aws configure`, see the account setup chapter).

terraform {
  # 1.11 or newer is needed for write-only arguments (password_wo, value_wo).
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

  # Tags added to every resource that supports tags.
  default_tags {
    tags = {
      Project   = var.name
      ManagedBy = "terraform"
    }
  }
}

# The account ID and region we are deploying into, used in names and policies.
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
