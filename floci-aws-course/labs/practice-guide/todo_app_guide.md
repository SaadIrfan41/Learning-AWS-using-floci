# Deploy a Todo App to AWS with Terraform: Step by Step

**Who this is for:** students who are new to both AWS and Terraform.
**What you will build:** a Todo app with a React frontend, a FastAPI backend and a PostgreSQL database, running on a real AWS account.
**How this guide works:** every step adds one AWS piece and the Terraform code for it. Each step ends with a command and a check. Do the steps in order. Do not skip ahead.

**Tools you need:** Terraform 1.10 or newer, AWS CLI v2, and the Session Manager plugin for the AWS CLI. The Terraform AWS provider used here is version 6.

**Before you start, read this:** AWS charges for running resources. Follow Part 0 first, and destroy everything at the end of every session (Part 9).

---

## Part 0: Account Setup

### Step 0.1: Set a budget alert

**What this is (AWS):** AWS Budgets sends you an email when your spending passes a limit.

In the AWS console, open **Billing and Cost Management → Budgets → Create budget**. Choose **Monthly cost budget**, set the amount to **5 USD**, and enter your email.

**Check:** the budget appears in the Budgets list.

### Step 0.2: Create a lab user for Terraform

**What this is (AWS):** IAM (Identity and Access Management) controls who can do what in your account. Do not use the root account for Terraform.

In the console, open **IAM → Users → Create user**. Name it `terraform-lab`. Attach the `AdministratorAccess` policy for this lab only. Create an access key for CLI use and save it somewhere safe.

> Delete this user at the end of the course. A user with administrator access is a risk if you keep it.

### Step 0.3: Create a named profile for the lab user

**What this is (AWS):** a profile is a named set of credentials and settings stored in your `.aws` folder. A named profile keeps the lab keys separate from any other AWS account you use.

```cmd
aws configure --profile lab
```

Enter the access key, the secret key, region `us-east-1`, and output format `json`.

Select the profile for this Command Prompt window:

```cmd
set AWS_PROFILE=lab
```

**Check:**

```cmd
aws sts get-caller-identity
```

The output must show your account and an ARN that ends with `user/terraform-lab`. Terraform also reads `AWS_PROFILE`, so every later step uses this profile.

> If `AWS_ACCESS_KEY_ID` or `AWS_SECRET_ACCESS_KEY` is set in this window, AWS uses those instead of the profile. Clear them with `set AWS_ACCESS_KEY_ID=` and `set AWS_SECRET_ACCESS_KEY=`.

### Step 0.4: Check your Terraform version

```cmd
terraform -version
```

**Check:** the version is `1.10.0` or newer. Update Terraform if it is older.

---

## Part 1: Project Setup

### Step 1.1: Create the project folder

```cmd
cd %USERPROFILE%
mkdir terraform-aws-todo
cd terraform-aws-todo
```

Create the empty files you will fill in during this guide:

```cmd
notepad versions.tf
notepad variables.tf
notepad provider.tf
```

When Notepad asks, choose **Yes** to create each file.

### Step 1.2: Pin the Terraform and provider versions

**What this is (Terraform):** `required_providers` tells Terraform which plugin to download and which version range to use. Pinning a version stops a future release from changing your code without warning.

Open `versions.tf` and paste:

```hcl
terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}
```

`source` is the registry address of the plugin. `~> 6.0` means any 6.x version, but not 7.0.

### Step 1.3: Add the first variables

**What this is (Terraform):** a variable is an input. You use `var.<name>` to read it. Variables keep values such as the region out of your resource code.

Open `variables.tf` and paste:

```hcl
variable "region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Short name used in resource names and tags"
  type        = string
  default     = "todo"
}
```

### Step 1.4: Configure the AWS provider

**What this is (Terraform):** the provider block sets how Terraform talks to AWS. `default_tags` adds the same tags to every resource that supports tags, so you do not repeat them.

Open `provider.tf` and paste:

```hcl
provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = var.project
      ManagedBy = "terraform"
    }
  }
}
```

Terraform reads your credentials from `aws configure`. You do not put keys in the code.

### Step 1.5: Initialize the project

```cmd
terraform init
```

**What this does:** downloads the AWS provider into `.terraform` and creates `.terraform.lock.hcl`. The lock file records the exact provider version. Commit it to Git; do not delete it.

**Check:** the output ends with `Terraform has been successfully initialized!`.

---

## Part 2: Networking (VPC)

Networking is the first thing to build because every other resource lives inside it.

### Step 2.1: Create the VPC

**What this is (AWS):** a VPC (Virtual Private Cloud) is your own private network inside AWS. You choose its address range, called a CIDR block. `10.0.0.0/16` gives you about 65,000 addresses.

Create the file `network.tf` and paste:

```hcl
resource "aws_vpc" "main" {
  cidr_block = "10.0.0.0/16"

  tags = {
    Name = "${var.project}-vpc"
  }
}
```

**What this is (Terraform):** `resource "<type>" "<name>"` declares one thing to create. `aws_vpc.main` is how other code refers to it. The `Name` tag is the label you see in the console.

**Run:**

```cmd
terraform plan
terraform apply
```

Type `yes` when asked.

**Check:** in the console, open **VPC → Your VPCs** and find `todo-vpc`.

### Step 2.2: Add an internet gateway

**What this is (AWS):** an internet gateway connects your VPC to the internet. Without it, nothing in the VPC can be reached from outside.

Add to `network.tf`:

```hcl
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project}-igw"
  }
}
```

**What this is (Terraform):** `aws_vpc.main.id` is a reference. Terraform sees the dependency and creates the VPC first.

**Run:** `terraform apply`

**Check:** **VPC → Internet gateways** shows `todo-igw`, attached to your VPC.

### Step 2.3: Add an availability zone variable

**What this is (AWS):** an Availability Zone (AZ) is a separate data center inside a region. The database needs subnets in two AZs.

Add to `variables.tf`:

```hcl
variable "az_a" {
  description = "First availability zone"
  type        = string
  default     = "us-east-1a"
}

variable "az_b" {
  description = "Second availability zone"
  type        = string
  default     = "us-east-1b"
}
```

**Check:** run `aws ec2 describe-availability-zones --region us-east-1 --query "AvailabilityZones[].ZoneName"`. Both names must appear in the list.

### Step 2.4: Create the public subnet

**What this is (AWS):** a subnet is a range of addresses inside the VPC that sits in one AZ. A public subnet is one that has a route to the internet gateway. The frontend and backend servers go here.

Add to `network.tf`:

```hcl
resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = var.az_a
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.project}-public"
  }
}
```

`map_public_ip_on_launch = true` gives each server launched here a public IP address.

**Run:** `terraform apply`

### Step 2.5: Create the two private subnets

**What this is (AWS):** a private subnet has no route to the internet. The database goes here. RDS needs two subnets in different AZs, even if you only use one database instance.

Add to `network.tf`:

```hcl
resource "aws_subnet" "private_a" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.11.0/24"
  availability_zone = var.az_a

  tags = {
    Name = "${var.project}-private-a"
  }
}

resource "aws_subnet" "private_b" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.12.0/24"
  availability_zone = var.az_b

  tags = {
    Name = "${var.project}-private-b"
  }
}
```

**Run:** `terraform apply`

### Step 2.6: Create a route table for the public subnet

**What this is (AWS):** a route table is a list of rules that say where network traffic goes. Each subnet uses one route table.

Add to `network.tf`:

```hcl
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project}-public-rt"
  }
}
```

**Run:** `terraform apply`

### Step 2.7: Add the internet route

**What this is (AWS):** the route `0.0.0.0/0` means "any address". This rule sends all traffic that is not inside the VPC to the internet gateway.

Add to `network.tf`:

```hcl
resource "aws_route" "public_internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.main.id
}
```

**What this is (Terraform):** `aws_route` adds one route to an existing route table. This is the current recommended way. Do not use the older inline `route {}` block inside `aws_route_table`, because it can conflict with separate `aws_route` resources.

**Run:** `terraform apply`

### Step 2.8: Attach the route table to the public subnet

**What this is (AWS):** the association connects a subnet to a route table. Without it, the subnet uses the VPC's default route table.

Add to `network.tf`:

```hcl
resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}
```

**Run:** `terraform apply`

**Check:** **VPC → Subnets → todo-public → Route table** shows `todo-public-rt`, and the route table has a route to the internet gateway.

### Step 2.9: Create the network ACL

**What this is (AWS):** a network ACL (access control list) is a firewall at the subnet level. Unlike security groups, it is **stateless**: a reply to an allowed request must be allowed separately. Use it as a second layer; security groups do most of the work.

Add to `network.tf`:

```hcl
resource "aws_network_acl" "public" {
  vpc_id     = aws_vpc.main.id
  subnet_ids = [aws_subnet.public.id]

  tags = {
    Name = "${var.project}-public-nacl"
  }
}
```

**Run:** `terraform apply`

### Step 2.10: Allow inbound HTTP through the ACL

**What this is (AWS):** each NACL rule has a number. Rules are checked from the lowest number up, and the first match wins.

Add to `network.tf`:

```hcl
resource "aws_network_acl_rule" "in_http" {
  network_acl_id = aws_network_acl.public.id
  rule_number    = 100
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
  from_port      = 80
  to_port        = 80
}
```

Use one `aws_network_acl_rule` resource for each rule. This is the current recommended style, instead of putting rules inline inside `aws_network_acl`.

**Run:** `terraform apply`

### Step 2.11: Allow inbound API traffic on port 8000

Add to `network.tf`:

```hcl
resource "aws_network_acl_rule" "in_api" {
  network_acl_id = aws_network_acl.public.id
  rule_number    = 110
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
  from_port      = 8000
  to_port        = 8000
}
```

**Run:** `terraform apply`

### Step 2.12: Allow return traffic on ephemeral ports

**What this is (AWS):** when your server answers a request, the reply goes to a random high port on the client. Stateless NACLs need those high ports allowed too, or replies get dropped. Ports 1024 to 65535 are the usual range.

Add to `network.tf`:

```hcl
resource "aws_network_acl_rule" "in_ephemeral" {
  network_acl_id = aws_network_acl.public.id
  rule_number    = 120
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
  from_port      = 1024
  to_port        = 65535
}
```

**Run:** `terraform apply`

### Step 2.13: Allow all outbound traffic from the ACL

**What this is (AWS):** outbound traffic lets the servers download Docker images and call AWS APIs. Protocol `-1` means all protocols.

Add to `network.tf`:

```hcl
resource "aws_network_acl_rule" "out_all" {
  network_acl_id = aws_network_acl.public.id
  rule_number    = 100
  egress         = true
  protocol       = "-1"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
}
```

**Run:** `terraform apply`

**Check:** **VPC → Network ACLs → todo-public-nacl → Inbound rules** shows three rules, and **Outbound rules** shows one.

---

## Part 3: Security Groups

**What this is (AWS):** a security group is a firewall attached to a server or database. It is **stateful**: replies are allowed automatically. You reference other security groups by ID, so a rule means "only servers in that group" instead of an IP address that might change.

**Rule for this part (Terraform):** create the security group with no inline `ingress` or `egress` blocks. Add each rule as its own `aws_vpc_security_group_ingress_rule` or `aws_vpc_security_group_egress_rule` resource. Mixing inline rules with separate rule resources makes them overwrite each other.

### Step 3.1: Create the frontend security group

Create the file `security.tf` and paste:

```hcl
resource "aws_security_group" "frontend" {
  name        = "${var.project}-frontend-sg"
  description = "Public web frontend"
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = "${var.project}-frontend-sg"
  }
}
```

**Run:** `terraform apply`

### Step 3.2: Allow HTTP to the frontend

**What this is (AWS):** a rule with `cidr_ipv4` allows traffic from an address range. `0.0.0.0/0` means the whole internet.

Add to `security.tf`:

```hcl
resource "aws_vpc_security_group_ingress_rule" "frontend_http" {
  security_group_id = aws_security_group.frontend.id
  description       = "HTTP from the internet"
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
}
```

`ip_protocol` is the name used by the current AWS resources. Older examples used `protocol`.

**Run:** `terraform apply`

### Step 3.3: Allow all outbound traffic from the frontend

**What this is (Terraform):** when Terraform creates a security group, it removes AWS's default "allow all outbound" rule. You must add an egress rule yourself, or the server cannot pull its Docker image.

Add to `security.tf`:

```hcl
resource "aws_vpc_security_group_egress_rule" "frontend_all_out" {
  security_group_id = aws_security_group.frontend.id
  description       = "Allow all outbound"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}
```

**Run:** `terraform apply`

### Step 3.4: Create the backend security group

Add to `security.tf`:

```hcl
resource "aws_security_group" "backend" {
  name        = "${var.project}-backend-sg"
  description = "FastAPI backend"
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = "${var.project}-backend-sg"
  }
}
```

**Run:** `terraform apply`

### Step 3.5: Allow the API port on the backend

**What this is (AWS):** the browser calls the backend API directly, so port 8000 must be reachable from the internet. In a production design you would put the backend behind a load balancer. That is outside this guide.

Add to `security.tf`:

```hcl
resource "aws_vpc_security_group_ingress_rule" "backend_api" {
  security_group_id = aws_security_group.backend.id
  description       = "API from the internet"
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 8000
  to_port           = 8000
  ip_protocol       = "tcp"
}
```

**Run:** `terraform apply`

### Step 3.6: Allow all outbound traffic from the backend

Add to `security.tf`:

```hcl
resource "aws_vpc_security_group_egress_rule" "backend_all_out" {
  security_group_id = aws_security_group.backend.id
  description       = "Allow all outbound"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}
```

**Run:** `terraform apply`

### Step 3.7: Create the database security group

Add to `security.tf`:

```hcl
resource "aws_security_group" "db" {
  name        = "${var.project}-db-sg"
  description = "PostgreSQL, reachable only from the backend"
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = "${var.project}-db-sg"
  }
}
```

**Run:** `terraform apply`

### Step 3.8: Allow PostgreSQL only from the backend

**What this is (AWS):** `referenced_security_group_id` means "allow traffic from any server that is in this security group". No IP address is needed, and it keeps working when the backend's IP changes.

Add to `security.tf`:

```hcl
resource "aws_vpc_security_group_ingress_rule" "db_from_backend" {
  security_group_id            = aws_security_group.db.id
  description                  = "PostgreSQL from backend only"
  referenced_security_group_id = aws_security_group.backend.id
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
}
```

**Run:** `terraform apply`

**Check:** **EC2 → Security Groups → todo-db-sg → Inbound rules** shows one rule whose source is `todo-backend-sg`, not an IP address.

---

## Part 4: The Database (RDS PostgreSQL)

**What this is (AWS):** RDS (Relational Database Service) runs PostgreSQL for you. AWS handles backups, patches and the server itself. You still choose the size, the network and the password rules.

### Step 4.1: Add database variables

Add to `variables.tf`:

```hcl
variable "db_name" {
  description = "Name of the database created inside PostgreSQL"
  type        = string
  default     = "todo"
}

variable "db_username" {
  description = "Master username for the database"
  type        = string
  default     = "todo_user"
}

variable "db_engine_version" {
  description = "PostgreSQL version. Look it up first (see the check below)"
  type        = string
  default     = "17.6"
}
```

**Check the valid versions:**

```cmd
aws rds describe-db-engine-versions --engine postgres --default-only --query "DBEngineVersions[0].EngineVersion" --output text
```

Set `db_engine_version` to a value this command or the console shows. The default `17.6` is a placeholder, so confirm it against the list before you apply.

**Note:** the password is not a variable. RDS creates it and stores it in AWS Secrets Manager. This is the current recommended way and keeps the password out of your code and your Terraform state.

### Step 4.2: Create the database subnet group

**What this is (AWS):** a DB subnet group tells RDS which subnets it may use. It must span at least two AZs.

Create the file `database.tf` and paste:

```hcl
resource "aws_db_subnet_group" "main" {
  name       = "${var.project}-db-subnets"
  subnet_ids = [aws_subnet.private_a.id, aws_subnet.private_b.id]

  tags = {
    Name = "${var.project}-db-subnets"
  }
}
```

**Run:** `terraform apply`

### Step 4.3: Create the PostgreSQL instance

**What this is (AWS):** `manage_master_user_password = true` tells RDS to generate the password and store it in Secrets Manager. Terraform never sees the password.

Add to `database.tf`:

```hcl
resource "aws_db_instance" "postgres" {
  identifier     = "${var.project}-db"
  engine         = "postgres"
  engine_version = var.db_engine_version
  instance_class = "db.t3.micro"

  allocated_storage = 20
  storage_encrypted = true

  db_name  = var.db_name
  username = var.db_username

  manage_master_user_password = true

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.db.id]
  publicly_accessible    = false

  skip_final_snapshot = true
  deletion_protection = false

  tags = {
    Name = "${var.project}-db"
  }
}
```

**What each important line does:**

| Line | Meaning |
|---|---|
| `publicly_accessible = false` | The database has no public IP. |
| `storage_encrypted = true` | The disk is encrypted. |
| `skip_final_snapshot = true` | Destroying the database does not leave a backup. This is only for labs. |
| `deletion_protection = false` | `terraform destroy` is allowed. Set it to `true` in real projects. |

**Run:** `terraform apply`

RDS takes 5 to 15 minutes to create. Wait for the command to finish.

**Check:** **RDS → Databases → todo-db** shows status `Available`.

### Step 4.4: Show the secret ARN

**What this is (Terraform):** an output prints a value after `apply`. You will use the secret's ARN later to let the backend read the password.

Create the file `outputs.tf` and paste:

```hcl
output "db_endpoint" {
  description = "Hostname of the database"
  value       = aws_db_instance.postgres.address
}

output "db_port" {
  description = "Port of the database"
  value       = aws_db_instance.postgres.port
}

output "db_secret_arn" {
  description = "ARN of the Secrets Manager secret that holds the database password"
  value       = aws_db_instance.postgres.master_user_secret[0].secret_arn
}
```

**Run:** `terraform apply`

**Check:** `terraform output db_secret_arn` prints an ARN. **Secrets Manager** in the console shows a secret named `rds!db-…` that matches it.

---

## Part 5: Identity for the Backend (IAM)

**What this is (AWS):** a server should not hold a password or a key. Instead it gets permissions from an IAM role. A role is a set of permissions that an EC2 instance can use by asking AWS for temporary credentials.

The backend needs one permission: read the database password from Secrets Manager. It also needs Session Manager, so you can open a shell on the server without SSH keys.

### Step 5.1: Create the role for EC2

**What this is (AWS):** the trust policy says *who* can use the role. Here, EC2 instances can.

Create the file `iam.tf` and paste:

```hcl
data "aws_iam_policy_document" "ec2_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "backend" {
  name               = "${var.project}-backend-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume_role.json
}
```

**What this is (Terraform):** `data "aws_iam_policy_document"` builds a JSON policy from HCL. Use it instead of writing raw JSON strings. It is easier to read and it checks your syntax.

**Run:** `terraform apply`

### Step 5.2: Allow Session Manager

**What this is (AWS):** the AWS-managed policy `AmazonSSMManagedInstanceCore` lets the instance register with Systems Manager. You will connect to the server through Session Manager in Part 8.

Add to `iam.tf`:

```hcl
resource "aws_iam_role_policy_attachment" "backend_ssm" {
  role       = aws_iam_role.backend.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}
```

**Run:** `terraform apply`

### Step 5.3: Allow reading only the database secret

**What this is (AWS):** the principle of least privilege means a role gets only the permissions it needs. This policy allows one action, `secretsmanager:GetSecretValue`, on one secret.

Add to `iam.tf`:

```hcl
data "aws_iam_policy_document" "read_db_secret" {
  statement {
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_db_instance.postgres.master_user_secret[0].secret_arn]
  }
}

resource "aws_iam_role_policy" "read_db_secret" {
  name   = "read-db-secret"
  role   = aws_iam_role.backend.id
  policy = data.aws_iam_policy_document.read_db_secret.json
}
```

**Run:** `terraform apply`

### Step 5.4: Create the instance profile

**What this is (AWS):** an EC2 instance cannot attach a role directly. It attaches an instance profile, which holds the role.

Add to `iam.tf`:

```hcl
resource "aws_iam_instance_profile" "backend" {
  name = "${var.project}-backend-profile"
  role = aws_iam_role.backend.name
}
```

**Run:** `terraform apply`

---

## Part 6: Servers (EC2)

### Step 6.1: Look up the latest Amazon Linux 2023 image

**What this is (AWS):** an AMI (Amazon Machine Image) is the template a server boots from. AWS publishes the latest Amazon Linux 2023 AMI ID in Systems Manager Parameter Store. Looking it up means you never hard-code an AMI ID that goes out of date.

Create the file `compute.tf` and paste:

```hcl
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}
```

**What this is (Terraform):** a `data` block reads something that already exists. A `resource` block creates something new.

**Run:** `terraform apply`

**Check:** `terraform console` then type `data.aws_ssm_parameter.al2023.value`. It prints an `ami-…` ID. Type `exit` to leave the console.

### Step 6.2: Add the image variables

Add to `variables.tf`:

```hcl
variable "instance_type" {
  description = "EC2 instance size for the frontend and backend"
  type        = string
  default     = "t3.micro"
}

variable "frontend_image" {
  description = "Frontend Docker image, for example ghcr.io/<owner>/<name>:latest"
  type        = string
}

variable "backend_image" {
  description = "Backend Docker image, for example ghcr.io/<owner>/<name>:latest"
  type        = string
}
```

`frontend_image` and `backend_image` have no default. You will set them in a file in Step 6.7.

### Step 6.3: Create the backend server

**What this is (AWS):** this is an EC2 instance, a virtual server. The backend goes in the public subnet, with the backend security group and the backend role.

Add to `compute.tf`:

```hcl
resource "aws_instance" "backend" {
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.backend.id]
  iam_instance_profile   = aws_iam_instance_profile.backend.name

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  tags = {
    Name = "${var.project}-backend"
  }
}
```

**What each important line does:**

| Line | Meaning |
|---|---|
| `http_tokens = "required"` | The instance uses IMDSv2, which needs a session token for metadata requests. This blocks a common class of attack, so always set it. |
| `http_put_response_hop_limit = 1` | Only the host can read instance metadata. The containers do not need it, so keep it at 1. |

**Run:** `terraform apply`

**Check:** **EC2 → Instances** shows `todo-backend` with state `running`.

### Step 6.4: Add the startup script for the backend

**What this is (AWS):** `user_data` is a script that runs once when the server first boots. The backend script installs Docker, reads the database password from Secrets Manager, and starts the backend container.

Create the folder and file. In cmd:

```cmd
mkdir templates
notepad templates\backend.sh.tftpl
```

Paste:

```bash
#!/bin/bash
set -euo pipefail

dnf install -y docker
systemctl enable --now docker

SECRET=$(aws secretsmanager get-secret-value \
  --region ${region} \
  --secret-id ${db_secret_arn} \
  --query SecretString --output text)

DB_PASSWORD=$(echo "$SECRET" | python3 -c 'import json,sys; print(json.load(sys.stdin)["password"])')

docker pull ${backend_image}
docker run -d --name todo-backend --restart unless-stopped \
  -p 8000:8000 \
  -e DATABASE_URL="postgresql://${db_username}:$DB_PASSWORD@${db_host}:${db_port}/${db_name}" \
  ${backend_image}
```

**What this is (Terraform):** `${region}` and similar names are filled in by Terraform before the script runs. `$SECRET` and `$DB_PASSWORD` are normal shell variables that run on the server.

**Important:** save this file with LF line endings, not CRLF. In VS Code, click **CRLF** in the bottom-right corner, choose **LF**, and save.

### Step 6.5: Connect the script to the backend server

Update the `aws_instance.backend` block in `compute.tf`. Add `user_data` and `user_data_replace_on_change`, and place them after `iam_instance_profile`:

```hcl
  user_data = templatefile("${path.module}/templates/backend.sh.tftpl", {
    region         = var.region
    db_secret_arn  = aws_db_instance.postgres.master_user_secret[0].secret_arn
    backend_image  = var.backend_image
    db_username    = var.db_username
    db_host        = aws_db_instance.postgres.address
    db_port        = aws_db_instance.postgres.port
    db_name        = var.db_name
  })

  user_data_replace_on_change = true
```

**What this is (Terraform):** `templatefile` fills in the variables in the script and returns the final text. `user_data_replace_on_change = true` means that when the script changes, Terraform replaces the server. Otherwise the change would not run, because `user_data` only runs at first boot.

**Run:** `terraform apply`

The server is replaced. Wait 2 to 3 minutes before you check it.

### Step 6.6: Create the frontend server

Add to `compute.tf`:

```hcl
resource "aws_instance" "frontend" {
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type         = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.frontend.id]

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  user_data = templatefile("${path.module}/templates/frontend.sh.tftpl", {
    frontend_image = var.frontend_image
    backend_ip     = aws_instance.backend.public_ip
  })

  user_data_replace_on_change = true

  tags = {
    Name = "${var.project}-frontend"
  }
}
```

The frontend block needs `templates/frontend.sh.tftpl`, which you create next. Run `terraform apply` after Step 6.7.

### Step 6.7: Add the frontend startup script

Create the file:

```cmd
notepad templates\frontend.sh.tftpl
```

Paste:

```bash
#!/bin/bash
set -euo pipefail

dnf install -y docker
systemctl enable --now docker

docker pull ${frontend_image}
docker run -d --name todo-frontend --restart unless-stopped \
  -p 80:80 \
  -e API_BASE_URL="http://${backend_ip}:8000" \
  ${frontend_image}
```

Save with LF line endings, as before.

**Note:** `API_BASE_URL` and the container port `80` are assumptions. Confirm both in the frontend image's README before you apply.

### Step 6.8: Set the image names

Create the file `terraform.tfvars` and paste your image names. Replace the placeholders with your real GHCR image paths:

```hcl
frontend_image = "ghcr.io/saadirfan41/REPLACE-frontend:latest"
backend_image  = "ghcr.io/saadirfan41/REPLACE-backend:latest"
```

**Note:** images on GHCR must be public for this step, or the server cannot pull them. Make each package public on GitHub under package settings.

**Run:** `terraform apply`

---

## Part 7: Outputs and Verification

### Step 7.1: Print the app addresses

Add to `outputs.tf`:

```hcl
output "frontend_url" {
  description = "Open this in your browser"
  value       = "http://${aws_instance.frontend.public_ip}"
}

output "backend_docs_url" {
  description = "API documentation (Swagger UI)"
  value       = "http://${aws_instance.backend.public_ip}:8000/docs"
}
```

**Run:** `terraform apply`, then `terraform output`.

### Step 7.2: Check the app

1. Open the `frontend_url` in a browser. Add a todo, then refresh the page. The todo should still be there.
2. Open `backend_docs_url`. You should see the FastAPI documentation page.

If the page does not load, wait 2 minutes and try again. Startup scripts take time.

### Step 7.3: Check the database is private

From your computer, this must **fail**:

```cmd
curl -v --connect-timeout 5 telnet://<db_endpoint>:5432
```

A timeout or a failed connection is correct. The database must not be reachable from the internet.

### Step 7.4: Open a shell on the backend with Session Manager

**What this is (AWS):** Session Manager opens a shell on an EC2 instance through the AWS API. No SSH port is open, and no key pair is needed.

Install the Session Manager plugin for the AWS CLI from the AWS documentation, then run:

```cmd
aws ssm start-session --target <backend-instance-id>
```

Get the ID with `terraform output` or from the EC2 console.

Once inside, check the container:

```bash
sudo docker ps
sudo docker logs todo-backend --tail 50
exit
```

---

## Part 8: Clean Up

### Step 8.1: Destroy everything

```cmd
terraform destroy
```

Type `yes`. RDS deletion takes several minutes.

### Step 8.2: Check the console

Look in these places for anything left over:

- **EC2 → Instances**
- **RDS → Databases** (and **Snapshots**)
- **Secrets Manager**. Deleted secrets stay in a 7-day recovery window before they are removed.
- **VPC → Your VPCs**

Delete anything left over by hand.

### Step 8.3: Delete the lab user

After the course, delete the `terraform-lab` IAM user and its access keys.

---

## Part 9: Costs

- **EC2 public IPv4 addresses:** AWS charges for each public IPv4 address, including the two servers in this guide.
- **EC2 instances and RDS:** a `t3.micro` and a `db.t3.micro` can be free-tier eligible for new accounts, but limits change. Check the Billing console.
- **Stopped instances still cost money** for their storage and public IPv4 addresses. Destroy them, do not just stop them.

**Rule:** run `terraform destroy` at the end of every session.

---

## Appendix: Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `No valid credential sources found` | Credentials not configured | Run `aws configure` |
| `Error: creating RDS DB Instance ... engine version` | `db_engine_version` not valid | Run the `describe-db-engine-versions` check from Step 4.1 |
| Backend page does not load | Startup script failed | Connect with Session Manager and run `sudo cat /var/log/cloud-init-output.log` |
| `$'\r': command not found` in the log | Script saved with CRLF | Save the `.tftpl` files as LF, then run `terraform apply` |
| `AccessDenied` reading the secret | Role policy wrong | Check Step 5.3 uses the right secret ARN |
| Browser cannot reach port 80 or 8000 | NACL or security group rule missing | Check Steps 2.10 to 2.13 and 3.2 and 3.5 |
| Frontend loads but adding a todo fails | Wrong API variable name or port | Check the frontend image README |
| `terraform destroy` fails on subnet | Something still attached | Delete the leftover resource in the console, then retry |

---

## Quick Reference

```cmd
terraform init        # first time, and after adding a provider
terraform fmt -recursive
terraform validate    # checks syntax
terraform plan        # preview changes
terraform apply       # make the changes
terraform output      # print values
terraform destroy     # delete everything
```