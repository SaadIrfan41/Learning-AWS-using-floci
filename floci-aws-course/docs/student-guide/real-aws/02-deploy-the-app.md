<!-- GENERATED from evidence/real-aws/02-deploy-the-app.template.md by evidence/real-aws/render_guide.py. Edit the template, not this file. -->
# Chapter 2: Deploy the todo app on AWS

## About this chapter

**Purpose:** deploy the todo app to your own AWS account with Terraform, one piece at a time, then prove that only the right connections are possible, and delete it all.

**What you'll be able to do by the end:**

- Keep Terraform state in S3, created by a small bootstrap project.
- Build a VPC with public and private subnets, and chain security groups tier by tier.
- Copy images from GHCR into your own ECR registry.
- Create an RDS PostgreSQL database whose password never appears in your code or your state.
- Start EC2 servers that install Docker and run the app by themselves, with IAM roles instead of keys.
- Put an Application Load Balancer in front, and open the app in your browser.
- Prove that the servers and the database can't be reached from the internet.

**How each step works:** you create **one new file** (or add a block to one), run `terraform apply`, read the plan, and check the result in the AWS console. Every file is complete as shown: type it in as it is. The answer key is in `infra-aws\`.

The plans below show the resource counts from the course's test run. Your IDs, account number and addresses will differ.

## 2.0 Before you start

- Chapter 1 is done: you have a budget alert and a `todo-aws` CLI profile.
- Docker Desktop is running.
- You work in a **real-AWS PowerShell window** (not the Floci one), in the repository root:

```powershell
$env:AWS_PROFILE = "todo-aws"
aws sts get-caller-identity --query Arn --output text
```

```
arn:aws:iam::123456789012:user/student-admin
```

Create the project folders:

```powershell
mkdir labs\todo-aws\bootstrap, labs\todo-aws\app\templates
```

> **Remember:** from the moment you finish step 11 until you run `terraform destroy` (step 13), you pay for the load balancer, two servers and a database: about $2 per day. Don't leave it running overnight.

## Step 1: A bucket for Terraform's state

**Why:** Terraform's state is its memory of what it built. In S3 it is versioned, encrypted, safe from a broken laptop, and locked while a command runs. As in Part 2, a small **bootstrap** project creates the bucket and keeps its own state locally, because the bucket can't hold the state of the code that creates it.

Bucket names are shared by **all AWS accounts in the world**, so the name includes your account ID.

**New file** `labs\todo-aws\bootstrap\main.tf`:

```hcl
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
```

Run it:

```powershell
cd labs\todo-aws\bootstrap
terraform init
terraform apply
```

```
Plan: 4 to add, 0 to change, 0 to destroy.
...
Apply complete! Resources: 4 added, 0 changed, 0 destroyed.

Outputs:

state_bucket = "todo-tfstate-123456789012"
```

**Console:** **S3** → `todo-tfstate-<your account ID>` → **Properties**: versioning Enabled, encryption SSE-S3. **Permissions**: Block all public access On.

## Step 2: The project and its backend

**Why:** the app project needs three small files before it can build anything: which Terraform and provider versions to use, where its state lives, and its first input variables.

**New file** `labs\todo-aws\app\versions.tf`. Compare it with Part 2's `providers.tf`: no endpoints, no fake keys. On real AWS the provider uses your CLI profile (`AWS_PROFILE`).

```hcl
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
```

**New file** `labs\todo-aws\app\variables.tf`:

```hcl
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
```

**New file** `labs\todo-aws\app\backend.tf`. A backend block can't use variables, so **replace `111122223333` with your account ID** (the bucket name printed in step 1):

```hcl
# Keep the state in the bucket made by ../bootstrap.
# A backend block can't use variables: replace the account ID with yours
# (bootstrap prints the full bucket name as `state_bucket`).

terraform {
  backend "s3" {
    bucket       = "todo-tfstate-111122223333"
    key          = "todo-app/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true # a "<key>.tflock" object while a command runs
  }
}
```

Initialise the project:

```powershell
cd ..\app
terraform init
```

```
Initializing the backend...

Successfully configured the backend "s3"! Terraform will automatically
use this backend unless the backend configuration changes.
...
Terraform has been successfully initialized!
```

## Step 3: The network

**Why:** everything with an IP address lives in a network you design. We use 2 Availability Zones (separate data centres), because a load balancer and an RDS subnet group both require two.

- **Public subnets** (`public-a`, `public-b`) have a route to the internet gateway: the load balancer and the two servers live here.
- **db subnets** (`db-a`, `db-b`) have **no** route to the internet at all: the database lives here.

A subnet is "public" only because of its route table, not because of its name.

**New file** `labs\todo-aws\app\network.tf`:

```hcl
# The network: a VPC with 4 subnets in 2 Availability Zones.
#   public-a, public-b : the load balancer and the two EC2 servers (they have an internet route)
#   db-a, db-b         : the database (no internet route at all)

locals {
  subnets = {
    "public-a" = { cidr = "10.0.1.0/24", az = "${var.region}a", public = true }
    "public-b" = { cidr = "10.0.2.0/24", az = "${var.region}b", public = true }
    "db-a"     = { cidr = "10.0.21.0/24", az = "${var.region}a", public = false }
    "db-b"     = { cidr = "10.0.22.0/24", az = "${var.region}b", public = false }
  }

  public_subnet_ids = [for key, subnet in aws_subnet.this : subnet.id if local.subnets[key].public]
  db_subnet_ids     = [for key, subnet in aws_subnet.this : subnet.id if !local.subnets[key].public]
}

resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true # RDS gives the database a DNS name; this lets the VPC resolve it

  tags = { Name = "${var.name}-vpc" }
}

resource "aws_subnet" "this" {
  for_each = local.subnets

  vpc_id                  = aws_vpc.main.id
  cidr_block              = each.value.cidr
  availability_zone       = each.value.az
  map_public_ip_on_launch = each.value.public

  tags = { Name = "${var.name}-${each.key}" }
}

# The VPC's door to the internet.
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${var.name}-igw" }
}

# Public subnets send all non-local traffic to the internet gateway.
# The db subnets keep the VPC's main route table, which only knows the VPC itself.
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = { Name = "${var.name}-public" }
}

resource "aws_route_table_association" "public" {
  for_each = { for key, value in local.subnets : key => value if value.public }

  subnet_id      = aws_subnet.this[each.key].id
  route_table_id = aws_route_table.public.id
}
```

Two things to notice:

- `local.subnets` is a map of objects, and `for_each` makes one subnet per key (Part 1, chapter 11).
- `local.public_subnet_ids` and `local.db_subnet_ids` are `for` expressions with an `if` filter. Later files use them instead of listing subnets by hand.

```powershell
terraform apply
```

```
Plan: 9 to add, 0 to change, 0 to destroy.
...
Apply complete! Resources: 9 added, 0 changed, 0 destroyed.
```

**Console:** **VPC** → **Your VPCs** → `todo-vpc` (10.0.0.0/16). **Subnets**: four `todo-*` subnets in two zones. **Route tables**: `todo-public` has `0.0.0.0/0 → igw-...` and is associated with the two public subnets.

## Step 4: Firewalls for each tier

**Why:** each tier accepts traffic **only from the tier in front of it**. If one part is broken into, it still can't reach what it has no business reaching.

```
internet → alb :80 → frontend :80
                   → backend :8000 → db :5432
```

Rules point at **another security group**, not at IP addresses: "whatever wears `todo-backend` may connect". Outbound is written out too, because Terraform removes AWS's default "allow everything out" rule. The servers may only make HTTPS calls out (to install Docker and to reach ECR, Parameter Store and S3), and the backend may also reach the database.

**New file** `labs\todo-aws\app\security_groups.tf`:

```hcl
# One security group per tier. Each tier accepts traffic only from the tier in front of it:
#   internet -> alb :80 -> frontend :80
#                       -> backend :8000 -> db :5432

resource "aws_security_group" "alb" {
  name        = "${var.name}-alb"
  description = "Load balancer: HTTP from the internet"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${var.name}-alb" }
}

resource "aws_security_group" "frontend" {
  name        = "${var.name}-frontend"
  description = "Frontend servers: only from the load balancer"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${var.name}-frontend" }
}

resource "aws_security_group" "backend" {
  name        = "${var.name}-backend"
  description = "Backend servers: only from the load balancer"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${var.name}-backend" }
}

resource "aws_security_group" "db" {
  name        = "${var.name}-db"
  description = "Database: only from the backend"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${var.name}-db" }
}

# --- Inbound rules

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTP from anywhere"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_ingress_rule" "frontend_from_alb" {
  security_group_id            = aws_security_group.frontend.id
  description                  = "Web pages from the load balancer"
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.alb.id
}

resource "aws_vpc_security_group_ingress_rule" "backend_from_alb" {
  security_group_id            = aws_security_group.backend.id
  description                  = "API from the load balancer"
  ip_protocol                  = "tcp"
  from_port                    = 8000
  to_port                      = 8000
  referenced_security_group_id = aws_security_group.alb.id
}

resource "aws_vpc_security_group_ingress_rule" "db_from_backend" {
  security_group_id            = aws_security_group.db.id
  description                  = "Postgres from the backend"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = aws_security_group.backend.id
}

# --- Outbound rules
# Terraform removes AWS's default "allow all outbound" rule, so every outbound path is written here.

resource "aws_vpc_security_group_egress_rule" "alb_to_frontend" {
  security_group_id            = aws_security_group.alb.id
  description                  = "To the frontend"
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.frontend.id
}

resource "aws_vpc_security_group_egress_rule" "alb_to_backend" {
  security_group_id            = aws_security_group.alb.id
  description                  = "To the backend"
  ip_protocol                  = "tcp"
  from_port                    = 8000
  to_port                      = 8000
  referenced_security_group_id = aws_security_group.backend.id
}

# The servers need HTTPS out, and nothing else: to the Amazon Linux package mirrors (Docker), ECR
# (images), SSM (secrets, Session Manager) and S3 (attachments). DNS, the instance metadata service
# and the time service use special addresses that security groups never filter.
resource "aws_vpc_security_group_egress_rule" "servers_https" {
  for_each = {
    frontend = aws_security_group.frontend.id
    backend  = aws_security_group.backend.id
  }

  security_group_id = each.value
  description       = "HTTPS to AWS services"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "backend_to_db" {
  security_group_id            = aws_security_group.backend.id
  description                  = "To the database"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = aws_security_group.db.id
}
```

```powershell
terraform apply
```

```
Plan: 13 to add, 0 to change, 0 to destroy.
...
Apply complete! Resources: 13 added, 0 changed, 0 destroyed.
```

**Console:** **VPC** → **Security groups** → `todo-db`: one inbound rule, PostgreSQL 5432 from the `todo-backend` group, and **no outbound rules**. (A database never starts connections; replies to allowed connections always go out, because security groups are stateful.)

## Step 5: A private bucket for attachments

**Why:** users attach images and PDFs to their todos, and the backend stores them in S3. A public bucket is one of the most common cloud leaks, so this one is closed: encrypted, versioned, owned by the account, and with every public-access block on.

**New file** `labs\todo-aws\app\storage.tf`:

```hcl
# The private bucket where the backend keeps users' attachments.
# Bucket names are global across all AWS accounts, so the account ID makes ours unique.

resource "aws_s3_bucket" "attachments" {
  bucket = "${var.name}-attachments-${data.aws_caller_identity.current.account_id}"

  # Lab only: lets `terraform destroy` delete the bucket even when files are still in it.
  force_destroy = true
}

resource "aws_s3_bucket_versioning" "attachments" {
  bucket = aws_s3_bucket.attachments.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "attachments" {
  bucket = aws_s3_bucket.attachments.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Objects always belong to the bucket owner; ACLs are switched off.
resource "aws_s3_bucket_ownership_controls" "attachments" {
  bucket = aws_s3_bucket.attachments.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "attachments" {
  bucket                  = aws_s3_bucket.attachments.id
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}
```

**New file** `labs\todo-aws\app\outputs.tf`:

```hcl
output "attachments_bucket" {
  value = aws_s3_bucket.attachments.bucket
}
```

```powershell
terraform apply
```

```
Plan: 5 to add, 0 to change, 0 to destroy.
...
Outputs:

attachments_bucket = "todo-attachments-123456789012"
```

**Prove it's private.** Ask for the bucket's contents without signing the request, as anyone on the internet would:

```powershell
$bucket = terraform output -raw attachments_bucket
curl.exe -s -o NUL -w "HTTP %{http_code}`n" "https://$bucket.s3.amazonaws.com/"
```

```
HTTP 403
```

**403 Forbidden**: S3 refuses anonymous requests.

## Step 6: Our own image registry, and the app's images in it

**Why:** the servers should run images from a registry **in your own account**. Your copy can't change or disappear when someone else's does, the servers pull it with their IAM role (no registry password anywhere), and **immutable tags** mean `1.0.0` always means exactly the same image.

**New file** `labs\todo-aws\app\registry.tf`:

```hcl
# Our own private image registry: one ECR repository per app image.
# The images come from GHCR; you copy them here with docker pull / tag / push.

resource "aws_ecr_repository" "app" {
  for_each = toset(["backend", "frontend"])

  name = "${var.name}-${each.key}"

  # A tag can never point at a different image once pushed: 1.0.0 always means the same thing.
  image_tag_mutability = "IMMUTABLE"

  # Lab only: lets `terraform destroy` delete the repository even when images are still in it.
  force_delete = true

  image_scanning_configuration {
    scan_on_push = true
  }
}

# Keep the 5 newest images per repository; older ones are deleted automatically.
resource "aws_ecr_lifecycle_policy" "app" {
  for_each   = aws_ecr_repository.app
  repository = each.value.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep the 5 newest images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 5
      }
      action = { type = "expire" }
    }]
  })
}
```

**Add to** `outputs.tf`:

```hcl
output "ecr_repository_urls" {
  description = "Where to push the app's images"
  value       = { for key, repo in aws_ecr_repository.app : repo.name => repo.repository_url }
}
```

```powershell
terraform apply
```

```
Plan: 4 to add, 0 to change, 0 to destroy.
...
ecr_repository_urls = {
  "todo-backend" = "123456789012.dkr.ecr.us-east-1.amazonaws.com/todo-backend"
  "todo-frontend" = "123456789012.dkr.ecr.us-east-1.amazonaws.com/todo-frontend"
}
```

**Copy the images from GHCR to ECR.** Docker logs in to your registry with a 12-hour password from ECR, then for each image: pull it from GHCR, give it a second name (its ECR address), and push it:

```powershell
$account  = aws sts get-caller-identity --query Account --output text
$registry = "$account.dkr.ecr.us-east-1.amazonaws.com"
aws ecr get-login-password | docker login --username AWS --password-stdin $registry

foreach ($app in "backend", "frontend") {
  docker pull "ghcr.io/saadirfan41/todo-${app}:1.0.0"
  docker tag  "ghcr.io/saadirfan41/todo-${app}:1.0.0" "$registry/todo-${app}:1.0.0"
  docker push "$registry/todo-${app}:1.0.0"
}
```

```
Login Succeeded
...
1.0.0: digest: sha256:... size: ...
```

Check:

```powershell
aws ecr describe-images --repository-name todo-backend --query "imageDetails[].imageTags" --output text
```

```
1.0.0
```

**Console:** **ECR** → **Private registry** → `todo-backend` → the `1.0.0` image, with its scan result (scan on push).

## Step 7: Secrets that never reach your code or state

**Why:** the app needs two secrets: the **database password**, and **JWT_SECRET**, the key that signs users' login tokens. Neither may appear in your code, in a plan, or in Terraform's state file (anyone who can read the state could read them).

- An **ephemeral** resource asks AWS for a random password. Terraform uses it during the run and never saves it.
- `value_wo` is a **write-only** argument: Terraform sends the value to AWS and doesn't store it.
- The values are kept in **SSM Parameter Store** as `SecureString` (encrypted). The backend server reads them when it starts (step 10).

You met all of this in Part 1, chapter 13.

**New file** `labs\todo-aws\app\secrets.tf`:

```hcl
# Two secrets the app needs: the database password and the key that signs login tokens.
# "ephemeral" values are used during one Terraform run only: they never reach the state file or a
# plan. "value_wo" (write-only) sends them to AWS without storing them in state either.
# Terraform sends new values only when var.secrets_version changes.

ephemeral "aws_secretsmanager_random_password" "db" {
  password_length = 32
  # Letters and digits only, so the password never needs escaping.
  exclude_punctuation = true
}

ephemeral "aws_secretsmanager_random_password" "jwt" {
  password_length     = 64
  exclude_punctuation = true
}

# Stored encrypted (SecureString, AWS managed KMS key alias/aws/ssm). The backend server reads them
# at start-up with its role.
resource "aws_ssm_parameter" "db_password" {
  name             = "/${var.name}/db/password"
  description      = "Master password of the ${var.name} database"
  type             = "SecureString"
  value_wo         = ephemeral.aws_secretsmanager_random_password.db.random_password
  value_wo_version = var.secrets_version
}

resource "aws_ssm_parameter" "jwt_secret" {
  name             = "/${var.name}/backend/jwt-secret"
  description      = "Key that signs the todo app's login tokens"
  type             = "SecureString"
  value_wo         = ephemeral.aws_secretsmanager_random_password.jwt.random_password
  value_wo_version = var.secrets_version
}
```

**Add to** `variables.tf`:

```hcl
variable "secrets_version" {
  description = "Change this number to create new random passwords for the database and the app"
  type        = number
  default     = 1
}
```

```powershell
terraform apply
```

```
Plan: 2 to add, 0 to change, 0 to destroy.
...
Apply complete! Resources: 2 added, 0 changed, 0 destroyed.
```

The state has no secret in it:

```powershell
terraform state show aws_ssm_parameter.db_password
```

```
    has_value_wo     = true
    ...
    type             = "SecureString"
    value            = (sensitive value)
    value_wo         = (write-only attribute)
    value_wo_version = 1
```

`value_wo` is `(write-only attribute)`: Terraform sent it to AWS and kept nothing. (`value` is only a sensitive placeholder here: in the state file it's empty.) **Console:** **Systems Manager** → **Parameter Store** → `/todo/db/password`, type SecureString. Its value is there, encrypted; only someone with permission to decrypt can see it.

## Step 8: The database (Amazon RDS)

**Why:** RDS runs PostgreSQL for you: AWS installs it, patches it, takes care of the disk, and gives you one address to connect to. Ours lives in the two db subnets, with no internet route and `publicly_accessible = false`, behind the `todo-db` security group.

Its password is the **same** ephemeral value as `/todo/db/password` from step 7, sent write-only with `password_wo`.

The last block holds **lab settings**: no backups, no final snapshot and no deletion protection, so the database is quick to create and to delete. A production database keeps backups, a final snapshot and deletion protection, and runs `multi_az = true` (a standby copy in the other zone).

**New file** `labs\todo-aws\app\database.tf`:

```hcl
# The database: PostgreSQL on Amazon RDS, in the two private db subnets.

# RDS needs subnets in at least two Availability Zones, even for a single database.
resource "aws_db_subnet_group" "main" {
  name       = "${var.name}-db"
  subnet_ids = local.db_subnet_ids
}

resource "aws_db_instance" "main" {
  identifier     = "${var.name}-db"
  engine         = "postgres"
  engine_version = "17" # major version only: RDS picks the newest 17.x and keeps it patched
  instance_class = var.db_instance_class

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true

  db_name  = var.name
  username = var.name
  # The same random password as /todo/db/password, sent write-only (never in the state).
  password_wo         = ephemeral.aws_secretsmanager_random_password.db.random_password
  password_wo_version = var.secrets_version

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.db.id]
  publicly_accessible    = false
  multi_az               = false # one copy; production would use true (a standby in the other AZ)

  auto_minor_version_upgrade = true

  # LAB SETTINGS. Production keeps backups and a final snapshot, and turns deletion protection on.
  backup_retention_period = 0
  skip_final_snapshot     = true
  deletion_protection     = false
  apply_immediately       = true
}
```

**Add to** `variables.tf`:

```hcl
variable "db_instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t4g.micro"
}
```

**Add to** `outputs.tf`:

```hcl
output "db_address" {
  description = "The database's private DNS name (reachable only from the backend)"
  value       = aws_db_instance.main.address
}
```

```powershell
terraform apply
```

```
Plan: 2 to add, 0 to change, 0 to destroy.
...
aws_db_instance.main: Still creating... [05m00s elapsed]
...
Apply complete! Resources: 2 added, 0 changed, 0 destroyed.

Outputs:
...
db_address = "todo-db.xxxxxxxxxxxx.us-east-1.rds.amazonaws.com"
```

RDS takes **5 to 10 minutes** to create a database. That's normal.

```powershell
aws rds describe-db-instances --db-instance-identifier todo-db --query "DBInstances[0].[DBInstanceStatus,EngineVersion,PubliclyAccessible]" --output text
```

```
available   17.x   False
```

**Console:** **RDS** → **Databases** → `todo-db`: Available, PostgreSQL 17, **Publicly accessible: No**, VPC `todo-vpc`, security group `todo-db`.

## Step 9: Identities for the servers

**Why:** the servers need to pull images, read the two secrets and use the bucket. They get **IAM roles**, not access keys: EC2 hands each server short-lived credentials that renew by themselves.

- The **trust policy** says *who may use the role*: only the EC2 service.
- Both servers get two AWS managed policies: **AmazonEC2ContainerRegistryReadOnly** (pull images) and **AmazonSSMManagedInstanceCore** (Session Manager: a shell without SSH, step 10).
- The backend alone gets its own policy: read exactly its two parameters, and read/write objects in the attachments bucket. Nothing else (least privilege).
- An **instance profile** is the holder that puts a role on an instance.

`setproduct` makes every (server, policy) pair, so 2 servers × 2 policies = 4 attachments, without writing them out one by one.

**New file** `labs\todo-aws\app\iam.tf`:

```hcl
# Identities for the two EC2 servers. Code on AWS never carries access keys: each server gets
# short-lived credentials from its role through the instance metadata service.

# Trust policy: only the EC2 service may give these roles to an instance.
data "aws_iam_policy_document" "ec2_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "server" {
  for_each = toset(["backend", "frontend"])

  name               = "${var.name}-${each.key}-server"
  assume_role_policy = data.aws_iam_policy_document.ec2_trust.json
}

# Both servers: pull images from ECR, and accept Session Manager connections (no SSH needed).
locals {
  server_managed_policies = {
    ecr = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
    ssm = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
  }

  server_policy_pairs = {
    for pair in setproduct(keys(aws_iam_role.server), keys(local.server_managed_policies)) :
    "${pair[0]}-${pair[1]}" => { role = pair[0], policy = local.server_managed_policies[pair[1]] }
  }
}

resource "aws_iam_role_policy_attachment" "server" {
  for_each = local.server_policy_pairs

  role       = aws_iam_role.server[each.value.role].name
  policy_arn = each.value.policy
}

# The backend only: its two secrets in Parameter Store, and the files in the attachments bucket.
data "aws_iam_policy_document" "backend" {
  statement {
    sid       = "ReadAppSecrets"
    actions   = ["ssm:GetParameter"]
    resources = [aws_ssm_parameter.db_password.arn, aws_ssm_parameter.jwt_secret.arn]
  }

  statement {
    sid       = "ListAttachmentsBucket"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.attachments.arn]
  }

  statement {
    sid       = "ReadWriteAttachments"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.attachments.arn}/*"]
  }
}

resource "aws_iam_role_policy" "backend" {
  name   = "${var.name}-backend-app"
  role   = aws_iam_role.server["backend"].id
  policy = data.aws_iam_policy_document.backend.json
}

# An instance profile is the "holder" that puts a role on an EC2 instance.
resource "aws_iam_instance_profile" "server" {
  for_each = aws_iam_role.server

  name = each.value.name
  role = each.value.name
}
```

```powershell
terraform apply
```

```
Plan: 9 to add, 0 to change, 0 to destroy.
...
Apply complete! Resources: 9 added, 0 changed, 0 destroyed.
```

**Console:** **IAM** → **Roles** → `todo-backend-server`: two AWS managed policies, one inline policy `todo-backend-app`, and a trust relationship with `ec2.amazonaws.com`.

## Step 10: The servers

**Why:** this is where the app starts running. Each server is an **Amazon Linux 2023** instance with a **start-up script** (*user data*) that EC2 runs once, as root, on the first boot. The script installs Docker, logs in to ECR with the server's role, pulls our image and starts the container.

Things to notice in `compute.tf`:

- The AMI (machine image) comes from AWS's public SSM parameter: always the newest Amazon Linux 2023, never a hard-coded ID that is different in every region.
- `metadata_options`: **IMDSv2** only (the safer version of the metadata service), and a hop limit of **2**, because the container sits one network hop further from it than the server itself. With a hop limit of 1, the backend container couldn't get the role's credentials, and S3 uploads would fail.
- `templatefile()` fills the `${...}` placeholders in the script with real values: the database address, the parameter names, the image address.
- `user_data_replace_on_change = true`: a changed script means a new server, not a reboot of the old one.

And in the backend's script:

- The two secrets are read from Parameter Store **on the server**, at boot, into a file only root can read. They never appear in the script, in the state or in the EC2 console.
- `PGSSLMODE=require`: RDS for PostgreSQL 15 and later refuses unencrypted connections (`rds.force_ssl` is on by default), so the app must use SSL.
- `COOKIE_SECURE=false`: our load balancer speaks plain HTTP. With HTTPS (a domain name and a certificate), this would be `true`.

**Save the two `.tftpl` files with LF line endings.** They run on Linux, and Windows line endings (CRLF) break them with errors like `$'\r': command not found`. In VS Code: click **CRLF** in the status bar, choose **LF**, save.

**New file** `labs\todo-aws\app\templates\backend.sh.tftpl`:

```bash
#!/bin/bash
# Start-up script of the backend server. EC2 runs it once, as root, on the first boot.
# Its output is in /var/log/cloud-init-output.log on the server.
# This file is a Terraform template: $${...} values are filled in by templatefile() in compute.tf.
set -euo pipefail

export AWS_REGION="${region}"

# 1. Docker, started now and on every boot.
dnf install -y docker
systemctl enable --now docker
command -v aws >/dev/null || dnf install -y awscli-2

# 2. Log in to our ECR with the server's role, then pull the backend image.
#    Retry for a minute: right after boot the role's credentials can take a few seconds.
for attempt in 1 2 3 4 5 6; do
  aws ecr get-login-password | docker login --username AWS --password-stdin "${registry}" && break
  echo "ECR login failed (attempt $attempt), retrying in 10 s"
  sleep 10
done
# The image may not be in ECR yet (for example right after a rebuild): keep trying for 10 minutes.
for attempt in $(seq 1 60); do
  docker pull "${image}" && break
  if [ "$attempt" -eq 60 ]; then echo "Image ${image} not found in ECR, giving up"; exit 1; fi
  echo "Image not in ECR yet (attempt $attempt), retrying in 10 s"
  sleep 10
done

# 3. The app's settings. The two secrets are read from Parameter Store now, so they never appear in
#    this script, in Terraform's state or in the EC2 console. The file is readable by root only.
umask 077
mkdir -p /etc/todo
cat > /etc/todo/backend.env <<EOF
DB_HOST=${db_host}
DB_PORT=5432
DB_NAME=${db_name}
DB_USER=${db_user}
DB_PASSWORD=$(aws ssm get-parameter --name "${db_password_param}" --with-decryption --query Parameter.Value --output text)
JWT_SECRET=$(aws ssm get-parameter --name "${jwt_secret_param}" --with-decryption --query Parameter.Value --output text)
PGSSLMODE=require
S3_BUCKET=${attachments_bucket}
AWS_REGION=${region}
COOKIE_SECURE=false
EOF

# 4. Run the backend. It applies its database migrations, then listens on port 8000.
#    --restart unless-stopped: Docker starts it again after a crash or a reboot.
docker run -d --name todo-backend --restart unless-stopped \
  -p 8000:8000 \
  --env-file /etc/todo/backend.env \
  "${image}"
```

**New file** `labs\todo-aws\app\templates\frontend.sh.tftpl`:

```bash
#!/bin/bash
# Start-up script of the frontend server. EC2 runs it once, as root, on the first boot.
# Its output is in /var/log/cloud-init-output.log on the server.
set -euo pipefail

export AWS_REGION="${region}"

# 1. Docker, started now and on every boot.
dnf install -y docker
systemctl enable --now docker
command -v aws >/dev/null || dnf install -y awscli-2

# 2. Log in to our ECR with the server's role, then pull the frontend image.
for attempt in 1 2 3 4 5 6; do
  aws ecr get-login-password | docker login --username AWS --password-stdin "${registry}" && break
  echo "ECR login failed (attempt $attempt), retrying in 10 s"
  sleep 10
done
# The image may not be in ECR yet (for example right after a rebuild): keep trying for 10 minutes.
for attempt in $(seq 1 60); do
  docker pull "${image}" && break
  if [ "$attempt" -eq 60 ]; then echo "Image ${image} not found in ECR, giving up"; exit 1; fi
  echo "Image not in ECR yet (attempt $attempt), retrying in 10 s"
  sleep 10
done

# 3. Run the frontend (nginx serving the React app) on port 80.
docker run -d --name todo-frontend --restart unless-stopped \
  -p 80:80 \
  "${image}"
```

**New file** `labs\todo-aws\app\compute.tf`:

```hcl
# Two EC2 servers, one per tier. Each starts Docker and runs one container of the app,
# pulled from our ECR repositories.

# The newest Amazon Linux 2023 image (x86_64), from AWS's public parameter: never a hard-coded AMI ID.
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

locals {
  registry = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${data.aws_region.current.region}.amazonaws.com"
}

resource "aws_instance" "backend" {
  ami                    = data.aws_ssm_parameter.al2023.insecure_value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.this["public-a"].id
  vpc_security_group_ids = [aws_security_group.backend.id]
  iam_instance_profile   = aws_iam_instance_profile.server["backend"].name

  # IMDSv2 only. Hop limit 2, so the container (one network hop further) can get the role's credentials.
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  user_data = templatefile("${path.module}/templates/backend.sh.tftpl", {
    region             = data.aws_region.current.region
    registry           = local.registry
    image              = "${aws_ecr_repository.app["backend"].repository_url}:${var.app_version}"
    db_host            = aws_db_instance.main.address
    db_name            = aws_db_instance.main.db_name
    db_user            = aws_db_instance.main.username
    db_password_param  = aws_ssm_parameter.db_password.name
    jwt_secret_param   = aws_ssm_parameter.jwt_secret.name
    attachments_bucket = aws_s3_bucket.attachments.bucket
  })
  # A changed start-up script means a new server, not a reboot of the old one.
  user_data_replace_on_change = true

  root_block_device {
    volume_type = "gp3"
    encrypted   = true
  }

  tags = { Name = "${var.name}-backend" }
}

resource "aws_instance" "frontend" {
  ami                    = data.aws_ssm_parameter.al2023.insecure_value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.this["public-b"].id
  vpc_security_group_ids = [aws_security_group.frontend.id]
  iam_instance_profile   = aws_iam_instance_profile.server["frontend"].name

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  user_data = templatefile("${path.module}/templates/frontend.sh.tftpl", {
    region   = data.aws_region.current.region
    registry = local.registry
    image    = "${aws_ecr_repository.app["frontend"].repository_url}:${var.app_version}"
  })
  user_data_replace_on_change = true

  root_block_device {
    volume_type = "gp3"
    encrypted   = true
  }

  tags = { Name = "${var.name}-frontend" }
}
```

**Add to** `variables.tf`:

```hcl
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
```

**Add to** `outputs.tf`:

```hcl
output "instance_ids" {
  description = "The two servers (connect with Session Manager)"
  value       = { backend = aws_instance.backend.id, frontend = aws_instance.frontend.id }
}
```

```powershell
terraform apply
```

```
Plan: 2 to add, 0 to change, 0 to destroy.
...
Apply complete! Resources: 2 added, 0 changed, 0 destroyed.
```

The servers now boot and run their scripts: give them **3 to 5 minutes**.

**Look inside, without SSH.** In the console: **EC2** → **Instances** → `todo-backend` → **Connect** → **Session Manager** → **Connect**. A terminal opens in your browser. No SSH key and no open port 22 were needed: the SSM agent on the server connects out to AWS over HTTPS, and your IAM user is allowed in. Run:

```bash
sudo tail -n 5 /var/log/cloud-init-output.log
sudo docker ps
curl -s localhost:8000/api/ready
```

The last line answers `{"status":"ready"}`: the backend is up **and** it reached the database. Type `exit` to close the session.

(If `docker ps` shows nothing, read the whole log: `sudo less /var/log/cloud-init-output.log`. The troubleshooting table at the end lists the usual causes.)

## Step 11: The front door

**Why:** the app needs one public address. The web page calls its API at `/api` on that same address, so the load balancer sends `/api/*` to the backend server and everything else to the frontend server. It also checks their health every 15 seconds and only sends traffic to servers that answer.

**New file** `labs\todo-aws\app\loadbalancer.tf`:

```hcl
# The front door: an Application Load Balancer in the two public subnets.
# The app's web page calls its API at /api on the same address, so one rule sends /api/* to the
# backend server and everything else goes to the frontend server.

resource "aws_lb" "main" {
  name               = "${var.name}-alb"
  load_balancer_type = "application"
  internal           = false
  subnets            = local.public_subnet_ids
  security_groups    = [aws_security_group.alb.id]
}

locals {
  targets = {
    frontend = { port = 80, health_path = "/healthz", instance_id = aws_instance.frontend.id }
    backend  = { port = 8000, health_path = "/api/health", instance_id = aws_instance.backend.id }
  }
}

# One target group per tier, with a health check: only healthy servers get traffic.
resource "aws_lb_target_group" "app" {
  for_each = local.targets

  name        = "${var.name}-${each.key}"
  vpc_id      = aws_vpc.main.id
  target_type = "instance"
  protocol    = "HTTP"
  port        = each.value.port

  health_check {
    path                = each.value.health_path
    matcher             = "200"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

resource "aws_lb_target_group_attachment" "app" {
  for_each = local.targets

  target_group_arn = aws_lb_target_group.app[each.key].arn
  target_id        = each.value.instance_id
  port             = each.value.port
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"

  # Anything no rule matches goes to the frontend.
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app["frontend"].arn
  }
}

resource "aws_lb_listener_rule" "api" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 10

  condition {
    path_pattern {
      values = ["/api/*"]
    }
  }

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app["backend"].arn
  }
}
```

**Add to** `outputs.tf`:

```hcl
output "app_url" {
  description = "Open this in your browser"
  value       = "http://${aws_lb.main.dns_name}"
}
```

```powershell
terraform apply
```

```
Plan: 7 to add, 0 to change, 0 to destroy.
...
Apply complete! Resources: 7 added, 0 changed, 0 destroyed.

Outputs:

app_url = "http://todo-alb-1234567890.us-east-1.elb.amazonaws.com"
...
```

Wait until both target groups are `healthy` (one to two minutes):

```powershell
foreach ($tg in "todo-frontend", "todo-backend") {
  $arn = aws elbv2 describe-target-groups --names $tg --query "TargetGroups[0].TargetGroupArn" --output text
  "$tg " + (aws elbv2 describe-target-health --target-group-arn $arn --query "TargetHealthDescriptions[0].TargetHealth.State" --output text)
}
```

```
todo-frontend healthy
todo-backend healthy
```

**Open the app:** `terraform output -raw app_url`, and paste the address into your browser. (A brand-new load balancer's name can take a minute or two to appear in DNS.)

1. **Sign up** with any email and a password of at least 8 characters.
2. Add todos, give one a due date, tick one as done.
3. Open **Files** on a todo and upload a small image or PDF.

**Console:** **S3** → `todo-attachments-...` → your file, under `users/<id>/todos/<id>/`. **EC2** → **Target groups**: both healthy.

Your project now has all 53 resources:

```powershell
terraform state list | Measure-Object -Line
```

```
Lines : 58
```

(53 resources plus 5 data sources: the account, the region, the AMI parameter and the two policy documents.)

## Step 12: Prove the firewalls

The app working proves the paths that should be **open**. Now prove the ones that should be **closed**, from your laptop, as an attacker on the internet would try.

**1. Through the load balancer: allowed.**

```powershell
$url = terraform output -raw app_url
curl.exe -s "$url/api/ready"
```

```
{"status":"ready"}
```

**2. Straight to the backend server: blocked.** The server has a public IP address, but its security group only accepts the load balancer:

```powershell
$ids = terraform output -json instance_ids | ConvertFrom-Json
$ip  = aws ec2 describe-instances --instance-ids $ids.backend --query "Reservations[0].Instances[0].PublicIpAddress" --output text
curl.exe -s -m 5 "http://${ip}:8000/api/health"
"curl exit code: $LASTEXITCODE"
```

```
curl exit code: 28
```

Exit code 28 means *timed out*: the packets are silently dropped. No answer at all, not even "refused".

**3. Straight to the database: blocked.** Its name resolves to a private address that the internet can't route to:

```powershell
Test-NetConnection (terraform output -raw db_address) -Port 5432 -WarningAction SilentlyContinue | Select-Object RemoteAddress, TcpTestSucceeded
```

```
RemoteAddress TcpTestSucceeded
------------- ----------------
10.0.21.47               False
```

Three layers keep it closed: the db subnets have no internet route, the database isn't publicly accessible, and its security group only accepts the backend.

## Step 13: Destroy it (every session)

**Why:** the load balancer, the servers, the public addresses and the database cost money every hour. Destroy them at the end of **every** session. The code rebuilds them in minutes.

```powershell
terraform destroy
```

```
Plan: 0 to add, 0 to change, 53 to destroy.
...
Destroy complete! Resources: 53 destroyed.
```

The database takes a few minutes to delete. Then check the console: **EC2** → no running `todo-*` instances, no load balancers; **RDS** → no databases; **VPC** → no `todo-vpc`.

The state bucket from step 1 stays (it's protected, and nearly free).

**To rebuild next session:** in a real-AWS window, run `aws login --profile todo-aws` if needed, then `terraform apply` in `labs\todo-aws\app`, then repeat the image copy from step 6 (the registry was deleted with everything else). The servers keep retrying the image pull for 10 minutes, so push the images right after `apply` finishes. Then wait for both target groups to be healthy (step 11).

**When the course is over:**

1. `terraform destroy` in `app` (above).
2. Delete the state bucket: **S3** → `todo-tfstate-...` → **Empty**, then **Delete**. (Terraform refuses, on purpose: `prevent_destroy`.)
3. If you made an access key (chapter 1, option B), delete it. If you used `aws login`: `aws logout --profile todo-aws`.
4. Check **Billing and Cost Management** → **Bills** after a day or two.

## 2.14 Troubleshooting

| You see | Why | Fix |
|---|---|---|
| `Error: Failed to get existing workspaces: ... NoSuchBucket` at `init` | The bucket name in `backend.tf` is wrong, or step 1 wasn't applied | Use the exact name from step 1's output |
| `No valid credential sources found` | No profile in this window, or the `aws login` session expired | `$env:AWS_PROFILE = "todo-aws"`; `aws login --profile todo-aws` |
| `BucketAlreadyExists` | Someone in the world already uses that name | The account ID in the name prevents this; check `name` |
| `docker push` says `no basic auth credentials` | The ECR login was skipped or ran in another window | Run the `get-login-password` line again |
| `tag invalid: The image tag '1.0.0' already exists` | Immutable tags | That image is already there: nothing to do |
| Target groups stay `unhealthy` | The start-up script failed, or the images aren't in ECR | Session Manager → `sudo less /var/log/cloud-init-output.log` |
| Log shows `$'\r': command not found` | A `.tftpl` file was saved with CRLF line endings | Save it with LF, then `terraform apply` (the server is replaced) |
| Log shows `Image ... not found in ECR, giving up` | The images weren't pushed within 10 minutes | Push them (step 6), then `terraform apply -replace=aws_instance.backend` (and `.frontend`) |
| Backend log: `database not reachable` | Security group rule or database not ready | Check `todo-db` allows 5432 from `todo-backend`; RDS status `available` |
| Uploads fail, backend log mentions credentials | The container can't reach the instance metadata service | `http_put_response_hop_limit = 2` in `compute.tf` |
| Browser: `DNS_PROBE_FINISHED_NXDOMAIN` | The load balancer's name isn't in DNS yet | Wait two minutes |
| Session Manager's **Connect** is greyed out | The SSM agent hasn't registered yet, or the role is missing | Wait 5 minutes after boot; check the instance's IAM role |
