# Terraform settings and the AWS provider, pointed at local Floci instead of real AWS.
# Docs checked 2026-11-26 (provider v6.74.0 source):
#   https://registry.terraform.io/providers/hashicorp/aws/latest/docs
#   https://registry.terraform.io/providers/hashicorp/aws/latest/docs/guides/custom-service-endpoints

terraform {
  # The Terraform CLI version this course was tested with. `~> 1.17.0` allows 1.17.x bug fixes only.
  required_version = "~> 1.17.0"

  required_providers {
    aws = {
      # Official AWS provider from the HashiCorp registry.
      source = "hashicorp/aws"
      # Exact provider version we tested. `terraform init` writes it to .terraform.lock.hcl.
      version = "6.74.0"
    }
  }
}

locals {
  # Floci's single API endpoint. Every AWS service listens on this one URL.
  floci_endpoint = "http://localhost:4566"
}

provider "aws" {
  # Floci's default region.
  region = "us-east-1"

  # Use the local "floci" profile from C:\Users\<you>\.aws (created in Step 1). It holds the dummy
  # keys (test/test) and endpoint_url = http://localhost:4566. That endpoint_url is a safety net:
  # any AWS service NOT listed in the endpoints block below still goes to Floci, never to real AWS.
  profile = "floci"

  # Safety lock: Terraform stops with an error if the credentials belong to any other account.
  # Floci's account is 000000000000, which no real AWS account can have. So even if an endpoint
  # were missing or wrong, Terraform could never change a real AWS account.
  allowed_account_ids = ["000000000000"]

  # Do not look for EC2 instance metadata (IMDS) on the laptop. It does not exist there and
  # the lookup would only slow Terraform down.
  skip_metadata_api_check = true

  # Use http://localhost:4566/<bucket> instead of http://<bucket>.localhost:4566,
  # because bucket-name subdomains of localhost do not resolve on Windows.
  s3_use_path_style = true

  # Send every service we use to Floci. This block has the highest priority of all endpoint
  # settings (above the AWS_ENDPOINT_URL variable), so Terraform reaches Floci even if
  # floci\env.ps1 was not loaded. Add a line here before using any new service.
  endpoints {
    autoscaling = local.floci_endpoint # Auto Scaling groups (Step 14)
    cloudwatch  = local.floci_endpoint # CloudWatch metrics and alarms (Step 15)
    dynamodb    = local.floci_endpoint # DynamoDB (Terraform state lock, if used in Step 7)
    ec2         = local.floci_endpoint # EC2, VPC, subnets, security groups, NACLs (Steps 4-6, 9, 11-13)
    ecr         = local.floci_endpoint # Container registry (Step 10)
    ecs         = local.floci_endpoint # ECS clusters, task definitions, services (Steps 11-13)
    efs         = local.floci_endpoint # EFS file system for the database files (Step 11)
    elbv2       = local.floci_endpoint # Application Load Balancer (Step 13)
    iam         = local.floci_endpoint # IAM roles, policies, instance profiles (Step 8)
    logs        = local.floci_endpoint # CloudWatch Logs (Step 15)
    rds         = local.floci_endpoint # RDS PostgreSQL (optional, Step 11)
    route53     = local.floci_endpoint # Private hosted zone behind Cloud Map (Step 11)
    s3          = local.floci_endpoint # S3 buckets (Steps 3, 7)
    # S3 Control: the provider uses it to read and write bucket TAGS (found in Step 3: without this
    # line the call went to real AWS). Its client puts the account ID in front of the host name
    # (000000000000.<host>), and Windows cannot resolve 000000000000.localhost. *.localhost.floci.io
    # is a public DNS name that always points to 127.0.0.1, so the prefixed name still reaches Floci.
    s3control        = "http://localhost.floci.io:4566"
    secretsmanager   = local.floci_endpoint # Random password generator (Step 11)
    servicediscovery = local.floci_endpoint # Cloud Map: db.todo.local (Steps 11-13)
    sns              = local.floci_endpoint # SNS topics for alarms (Step 15)
    ssm              = local.floci_endpoint # Parameter Store, Run Command (Steps 11, 15)
    sts              = local.floci_endpoint # Identity checks, used by allowed_account_ids above
  }

  # Tags added to every resource this provider creates, so students can spot course resources.
  default_tags {
    tags = {
      Project   = "floci-aws-course"
      ManagedBy = "terraform"
    }
  }
}
