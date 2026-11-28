# The local (Floci) environment. Each module builds one part of the architecture.
# Modules are added step by step: network (Step 5), NACLs (6), storage (7), security (8-9), registry (10), cluster + database (11), EC2 lab (9b), ...

# Step 5: VPC, subnets, internet gateway, NAT gateway, route tables.
module "network" {
  # Path to the module folder, relative to this file.
  source = "../../modules/network"

  name       = var.name
  vpc_cidr   = var.vpc_cidr
  subnets    = var.subnets
  nat_subnet = var.nat_subnet

  # Step 6 test switch, normally false. Run with -var="nacl_db_deny_test=true" to add the DENY rule.
  nacl_db_deny_test = var.nacl_db_deny_test
}

# Step 7: S3 bucket for todo attachments. (The Terraform state bucket lives in infra/bootstrap.)
module "storage" {
  source = "../../modules/storage"

  bucket_name = "${var.name}-attachments"
  # Classroom setting: allow `terraform destroy` to remove the bucket with its files (Step 16).
  force_destroy = true
}

# Step 8: IAM roles for the ECS tasks. Step 9: security groups.
module "security" {
  source = "../../modules/security"

  name   = var.name
  vpc_id = module.network.vpc_id
  # Step 9 test switch, normally true. -var="db_allow_backend=false" removes backend -> db.
  db_allow_backend       = var.db_allow_backend
  attachments_bucket_arn = module.storage.bucket_arn
  # Classroom: allow `aws sts assume-role` on the task roles so students can test them (Step 8).
  allow_role_testing = true
}

# Step 10: private ECR repositories for the app images (copied from GHCR by students).
module "registry" {
  source = "../../modules/registry"

  repositories = ["${var.name}-frontend", "${var.name}-backend"]
  # Step 10 test switch, normally 10. -var="ecr_keep_images=2" shows the lifecycle rule expiring images.
  keep_images = var.ecr_keep_images
  # Classroom setting: allow `terraform destroy` to remove repositories that still hold images (Step 16).
  force_delete = true
}

# Step 11: the ECS cluster and the private DNS namespace (todo.local) every app service uses.
module "cluster" {
  source = "../../modules/cluster"

  name      = var.name
  vpc_id    = module.network.vpc_id
  namespace = "${var.name}.local"
}

# Step 11: Postgres as an ECS service, data on EFS, password in SSM, reachable as db.todo.local.
module "database" {
  source = "../../modules/database"

  name                  = var.name
  cluster_arn           = module.cluster.cluster_arn
  namespace_id          = module.cluster.namespace_id
  namespace_name        = module.cluster.namespace_name
  subnet_ids            = [for k, id in module.network.subnet_ids : id if startswith(k, "db-")]
  db_security_group_id  = module.security.security_group_ids["db"]
  efs_security_group_id = module.security.security_group_ids["efs"]
  execution_role_arn    = module.security.task_execution_role_arn
  # Official Postgres image (Alpine variant), pinned to an exact version. See versions.md.
  image            = "public.ecr.aws/docker/library/postgres:17.12-alpine"
  db_name          = var.name
  password_version = var.db_password_version
}

# Step 9b: EC2 lab (one instance, user data, tags, SSM Run Command, egress rules).
# Off by default. Turn it on in terraform.tfvars with ec2_lab_enabled = true for the lab, off again after.
module "ec2_lab" {
  source = "../../modules/ec2-lab"
  count  = var.ec2_lab_enabled ? 1 : 0

  name                 = var.name
  vpc_id               = module.network.vpc_id
  subnet_id            = module.network.subnet_ids["app-a"]
  db_security_group_id = module.security.security_group_ids["db"]
  allow_http_out       = var.ec2_lab_allow_http_out
  allow_db_out         = var.ec2_lab_allow_db_out
  db_allows_lab        = var.ec2_lab_db_allows_lab
}
