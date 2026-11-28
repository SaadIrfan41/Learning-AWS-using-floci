# Remote state (Step 7): keep this environment's Terraform state in the S3 bucket made by
# infra/bootstrap, instead of a terraform.tfstate file on one laptop.
# Docs (checked 2026-11-26): https://developer.hashicorp.com/terraform/language/backend/s3
#
# Why remote state: a team shares one copy of the truth, old versions are kept (bucket versioning),
# and a lock stops two people from running `terraform apply` at the same time.
#
# A backend block cannot use variables or locals: Terraform reads it before anything else.
# That's why the Floci URL is written out in full here.

terraform {
  backend "s3" {
    # Bucket created by infra/bootstrap.
    bucket = "floci-course-tfstate"
    # Path of the state file inside the bucket. One key per environment.
    key    = "envs/local/terraform.tfstate"
    region = "us-east-1"
    # Same local profile as the provider: dummy keys + endpoint_url safety net.
    profile = "floci"

    # Encrypt the state and lock files at rest.
    encrypt = true
    # State locking with a small "<key>.tflock" object in the same bucket. S3 only creates it if it
    # does not exist yet (a conditional write), so a second `terraform apply` must wait.
    # This replaces the older DynamoDB lock table, which Terraform now marks as deprecated.
    use_lockfile = true

    # Send the backend's S3 and STS calls to Floci, with path-style URLs (see providers.tf).
    endpoints = {
      s3  = "http://localhost:4566"
      sts = "http://localhost:4566"
    }
    use_path_style          = true
    skip_metadata_api_check = true
  }
}
