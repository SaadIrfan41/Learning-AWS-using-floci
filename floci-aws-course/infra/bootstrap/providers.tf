# Bootstrap: creates the S3 bucket that will hold the Terraform state of infra/envs/local.
# This folder is its own Terraform project with its OWN state, which stays local
# (infra/bootstrap/terraform.tfstate). It can't keep its state in the bucket it is creating:
# that's the "chicken and egg" problem every team solves this way.
# Run it once, before the first `terraform init` that uses the S3 backend (Step 7).

terraform {
  # Same versions as infra/envs/local.
  required_version = "~> 1.17.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.74.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
  # Local "floci" profile: dummy keys plus endpoint_url = http://localhost:4566 (safety net).
  profile = "floci"
  # Safety lock: refuse to run against any account except Floci's.
  allowed_account_ids     = ["000000000000"]
  skip_metadata_api_check = true
  # Path-style S3 URLs, because <bucket>.localhost doesn't resolve on Windows.
  s3_use_path_style = true

  # Only the services this folder uses. See infra/envs/local/providers.tf for why each is needed.
  endpoints {
    s3        = "http://localhost:4566"
    s3control = "http://localhost.floci.io:4566" # bucket tags (account-ID host prefix)
    sts       = "http://localhost:4566"
  }

  default_tags {
    tags = {
      Project   = "floci-aws-course"
      ManagedBy = "terraform"
    }
  }
}
