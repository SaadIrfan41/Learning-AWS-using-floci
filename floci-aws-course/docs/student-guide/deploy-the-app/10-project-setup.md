# Chapter 10: The project, variables, modules and remote state

Your folder: `labs/todo-app` (you create every file in it yourself)

## About this lab

**Purpose:** Part 2 builds the AWS home of a real application, the **todo app**, one piece per chapter, until you open it in your browser in chapter 19. This chapter sets up the project: the folder layout, three Terraform features you haven't used yet (**input variables**, **modules**, **remote state**), and the S3 bucket that keeps your Terraform state.

**AWS services in this lab**

| Service | Stands for | What it does | Why we use it here |
|---|---|---|---|
| **S3** | **Simple Storage Service** | Stores files in buckets (chapter 1). | One bucket, `floci-course-tfstate`, holds Terraform's **state file** instead of your laptop. |
| **STS** | **Security Token Service** | Answers "who am I?" (chapter 1). | Terraform checks you are in Floci's account `000000000000`. |

**What you build:** the state bucket (with versioning, encryption and no public access), and an empty project in `envs/local` that keeps its state in that bucket.

**What you'll be able to do by the end:**

- Describe the todo app's architecture and which AWS service does what.
- Write input variables with types, defaults and validation, and give them values in `terraform.tfvars`.
- Explain what a module is, and how values go in (variables) and come out (outputs).
- Explain why teams keep state in S3, and set up an S3 backend with locking.

## 10.1 What you are going to build

The todo app has three parts. You already know them as containers; on AWS each becomes a **service** that runs by itself:

| Part | What it is | Runs as |
|---|---|---|
| **frontend** | The React web page, served by nginx | ECS service `todo-frontend` |
| **backend** | The API (FastAPI, Python). Handles logins, todos and file uploads | ECS service `todo-backend` |
| **database** | PostgreSQL, where the todos are stored | ECS service `todo-db`, files on EFS |

By the end of Part 2 the whole picture looks like this. The red **ch N** tag on each part names the chapter that builds it:

![Architecture of the todo app on AWS: browser, load balancer, the frontend, backend and database ECS services in public, app and database subnets across two Availability Zones, EFS, and the regional services ECR, S3, IAM, SSM, Cloud Map and CloudWatch Logs](images/architecture.svg)

How to read it:

- **Follow a request** (solid arrows): your browser → internet gateway → **load balancer** in the public subnets. `/api/*` goes to the **backend**, everything else to the **frontend**. The backend reaches the **database** at `db.todo.local:5432`, and the database keeps its files on **EFS**.
- **Three layers of subnets**, each in two Availability Zones: **public** (only the load balancer and the NAT gateway), **app** and **database** (both private: nothing on the internet can reach them directly).
- **Every arrow crosses a security group** (one per tier, chapter 15). Only the arrows drawn are allowed: for example, the frontend can't talk to the database.
- **Regional services** (right) live outside the VPC: the tasks pull their images from **ECR**, read secrets from **SSM**, and write logs to **CloudWatch** (dashed arrows). The backend stores uploaded files in **S3**.
- The dashed **EC2 lab instance** is the side lab in chapter 20. The app doesn't need it.

| Chapter | You add | AWS services |
|---|---|---|
| 10 | Project, state bucket | S3 |
| 11 | Network: VPC, 6 subnets in 2 zones, gateways, route tables | VPC |
| 12 | Network ACL for the database subnets | VPC |
| 13 | Private bucket for uploaded files | S3 |
| 14 | IAM roles for the containers | IAM, STS |
| 15 | Security groups, one per tier | VPC |
| 16 | Private image registry, and the app's images in it | ECR |
| 17 | Container cluster, database service, secrets, shared disk | ECS, EFS, SSM, Cloud Map, CloudWatch Logs |
| 18 | Load balancer | ELB |
| 19 | Backend and frontend services. **The app runs.** Prove the security groups | ECS |
| 20 | Side lab: a virtual server, to learn EC2 and outbound rules | EC2, SSM |
| 21 | Tear it all down; Floci vs AWS | — |

## 10.2 The folder layout

Real projects keep reusable building blocks (**modules**) apart from the places that use them (**environments**). You'll use the same layout as the course's own code in `infra/`:

```
labs/todo-app/
├── bootstrap/            makes the state bucket (this chapter). Own state, kept locally
├── envs/
│   └── local/            the environment you deploy to Floci. You run terraform HERE
│       ├── providers.tf  terraform block + AWS provider pointed at Floci
│       ├── backend.tf    where the state lives (the S3 bucket)
│       ├── variables.tf  inputs of this environment
│       ├── terraform.tfvars  the values of those inputs
│       ├── main.tf       one "module" block per building block
│       └── outputs.tf    values printed after apply
└── modules/
    ├── network/          VPC, subnets, gateways (chapter 11)
    ├── storage/          attachments bucket (chapter 13)
    └── ...               one folder per building block
```

Another environment (say `envs/staging`) would use the **same modules** with different values. That is the point of the split.

**The answer key:** the course's finished code is in `infra/`, with the same layout. If you get stuck, compare your file with the same file there. Type the code yourself, though: reading it while you type is how you learn it.

How code is shown in this part:

- **New file** `path`: create this file with exactly this content.
- **Add to** `path`: add this block at the end of the file (it already exists).
- **Replace** in `path`: replace the block that starts with the same first line.

Paths are relative to `labs\todo-app`. The comments in the code are part of the lesson: read them. You may leave them out when you type.

## 10.3 Input variables

So far, values such as names were written straight into resources, or into locals (chapter 7). **Input variables** are the *parameters* of a configuration: whoever runs it can set them without touching the code.

```hcl
variable "name" {
  description = "Prefix for resource names" # shown in errors and docs: always write one
  type        = string                      # Terraform refuses values of another type
  default     = "todo"                      # optional: without it, a value is required
}
```

You read it as `var.name`. Values can come from (later wins):

| Source | Example |
|---|---|
| `default` in the block | `default = "todo"` |
| `terraform.tfvars` (loaded automatically) | `name = "todo"` |
| A file you name | `terraform plan "-var-file=staging.tfvars"` |
| The command line | `terraform plan "-var=name=demo"` |

Types you'll use: `string`, `number`, `bool`, `list(string)`, `set(string)`, `map(string)`, and `object({...})` for a record with named fields. A **validation** block refuses bad values *before* anything is created:

```hcl
variable "subnets" {
  type = map(object({ cidr = string, az = string, tier = string }))
  validation {
    condition     = alltrue([for s in values(var.subnets) : contains(["public", "app", "db"], s.tier)])
    error_message = "Each subnet's tier must be \"public\", \"app\" or \"db\"."
  }
}
```

Locals vs variables: a **variable** is an input that the caller may change; a **local** is an internal name for a computed value that the caller can't override.

## 10.4 Modules

A **module** is a folder of `.tf` files. Every configuration is a module already (the folder you run Terraform in is the *root module*). A root module can **call** other modules:

```hcl
module "network" {                   # "network" = the name you refer to it by
  source   = "../../modules/network" # folder with the module's code (a local path here)
  name     = var.name                # every other argument fills one of the module's variables
  vpc_cidr = var.vpc_cidr
}

output "vpc_id" {
  value = module.network.vpc_id # read one of the module's OUTPUTS
}
```

- **In:** the module's `variable` blocks are its inputs. The caller must set every variable without a default.
- **Out:** only values the module declares as `output` can be read outside, as `module.<name>.<output>`. Everything else stays private, as with a function in a programming language.
- Modules connect through these values: `vpc_id = module.network.vpc_id` passes the VPC from one module to another, and Terraform orders the work from such references (chapter 4).
- After you **add** a module block, run `terraform init` (it registers the module folder). After you only **edit** a module's files, you don't need to.
- In a plan, resources inside a module get addresses such as `module.network.aws_vpc.this`.

`source` can also be a Git URL or a registry module (`terraform-aws-modules/vpc/aws`). We write our own so you see every resource.

## 10.5 Remote state

The state file (chapter 1) is Terraform's memory. On your laptop it has three problems:

1. **One copy.** A broken disk or a deleted folder, and Terraform forgets everything it built.
2. **No sharing.** A teammate on another laptop has no idea what exists.
3. **No lock.** Two `terraform apply` runs at the same time can corrupt it.

So teams keep it in a **backend**, usually an S3 bucket:

- The bucket has **versioning**: every old version of the state is kept, so a bad apply can be undone.
- It is **encrypted** and **never public**: state can contain secrets.
- **Locking:** before changing anything, Terraform writes a small `<state>.tflock` file next to the state. S3 only creates it if it doesn't exist yet, so a second `apply` has to wait. (Older guides use a DynamoDB table for the lock. Terraform 1.17 marks that as deprecated.)

**The chicken and the egg:** the state bucket must exist *before* Terraform can keep state in it, and you want Terraform to make it. The usual answer, and ours: a tiny separate project (`bootstrap`) creates the bucket and keeps **its own** state locally. You run it once.

## 10.6 Lab: the state bucket

Open PowerShell in the repository root, point the window at Floci, and create the folders:

```powershell
. .\floci\env.ps1
New-Item -ItemType Directory labs\todo-app\bootstrap, labs\todo-app\envs\local, labs\todo-app\modules -Force | Out-Null
cd labs\todo-app\bootstrap
```

**New file** `bootstrap/providers.tf`:

```hcl
# Bootstrap: creates the S3 bucket that holds the Terraform state of envs/local.
# This folder is its own Terraform project with its OWN state, which stays local
# (bootstrap/terraform.tfstate). It can't keep its state in the bucket it is creating.
# Run it once, before the first `terraform init` in envs/local.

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
  region = "us-east-1"
  # Local "floci" profile: dummy keys plus endpoint_url = http://localhost:4566 (chapter 0).
  profile = "floci"
  # Safety lock: refuse to run against any account except Floci's.
  allowed_account_ids     = ["000000000000"]
  skip_metadata_api_check = true
  # Path-style S3 URLs, because <bucket>.localhost doesn't resolve on Windows (chapter 5).
  s3_use_path_style = true

  endpoints {
    s3        = "http://localhost:4566"
    s3control = "http://localhost.floci.io:4566" # bucket tags (chapter 5)
    sts       = "http://localhost:4566"
  }

  default_tags {
    tags = {
      Project   = "floci-aws-course"
      ManagedBy = "terraform"
    }
  }
}
```

**New file** `bootstrap/main.tf`:

```hcl
# The Terraform state bucket.

variable "state_bucket_name" {
  description = "Name of the bucket that stores Terraform state"
  type        = string
  default     = "floci-course-tfstate"
}

resource "aws_s3_bucket" "state" {
  bucket = var.state_bucket_name

  # Protect the state: `terraform destroy` in this folder stops with an error instead of deleting
  # the bucket (and with it the record of everything Terraform built).
  lifecycle {
    prevent_destroy = true
  }

  tags = { Name = var.state_bucket_name, Purpose = "terraform-state" }
}

# Keep every old version of the state file, so a bad apply or an accidental delete can be undone.
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

# Encrypt state files at rest (state can contain passwords and other secrets).
resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default {
      # AES256 = S3-managed keys (SSE-S3). Free, no KMS key to manage.
      sse_algorithm = "AES256"
    }
  }
}

# Never allow public access to the state bucket, whatever ACLs or policies are added later.
resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

output "state_bucket" {
  description = "The bucket envs/local/backend.tf points at"
  value       = aws_s3_bucket.state.bucket
}
```

Run it:

```powershell
terraform init
terraform apply
```

```
  # aws_s3_bucket.state will be created
  # aws_s3_bucket_public_access_block.state will be created
  # aws_s3_bucket_server_side_encryption_configuration.state will be created
  # aws_s3_bucket_versioning.state will be created

Plan: 4 to add, 0 to change, 0 to destroy.
...
  Enter a value: yes

aws_s3_bucket.state: Creating...
aws_s3_bucket.state: Creation complete after 0s [id=floci-course-tfstate]
aws_s3_bucket_public_access_block.state: Creating...
aws_s3_bucket_versioning.state: Creating...
aws_s3_bucket_server_side_encryption_configuration.state: Creating...
aws_s3_bucket_public_access_block.state: Creation complete after 0s [id=floci-course-tfstate]
aws_s3_bucket_server_side_encryption_configuration.state: Creation complete after 0s [id=floci-course-tfstate]
aws_s3_bucket_versioning.state: Creation complete after 1s [id=floci-course-tfstate]

Apply complete! Resources: 4 added, 0 changed, 0 destroyed.

Outputs:

state_bucket = "floci-course-tfstate"
```

**Check it:**

```powershell
aws s3api get-bucket-versioning --bucket floci-course-tfstate
```

```
{
    "Status": "Enabled"
}
```

**UI:** http://localhost:4500 → **Storage** → `floci-course-tfstate`. Versioning shows **Enabled**. The bucket is empty: no project uses it yet.

**Try it:** run `terraform destroy` here. It stops with `Instance cannot be destroyed` because of `prevent_destroy`. That's the safety catch working.

## 10.7 Lab: the empty environment

```powershell
cd ..\envs\local
```

**New file** `envs/local/providers.tf`:

```hcl
# Terraform settings and the AWS provider, pointed at Floci instead of real AWS.

terraform {
  required_version = "~> 1.17.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.74.0"
    }
  }
}

locals {
  # Floci's single API endpoint. Every AWS service listens on this one URL.
  floci_endpoint = "http://localhost:4566"
}

provider "aws" {
  region = "us-east-1"

  # The "floci" profile from chapter 0: dummy keys (test/test) and endpoint_url = http://localhost:4566.
  # That endpoint_url is a safety net: a service missing from the endpoints block still goes to Floci.
  profile = "floci"

  # Safety lock: stop if the credentials belong to any account other than Floci's 000000000000.
  allowed_account_ids = ["000000000000"]

  # There is no EC2 metadata service on a laptop; don't look for one.
  skip_metadata_api_check = true

  # http://localhost:4566/<bucket>, because bucket subdomains of localhost don't resolve on Windows.
  s3_use_path_style = true

  # Every service Part 2 uses, sent to Floci. Add a line here before using a new service.
  endpoints {
    ec2   = local.floci_endpoint # VPC, subnets, security groups, NACLs, EC2 (chapters 11-15, 20)
    ecr   = local.floci_endpoint # container registry (16)
    ecs   = local.floci_endpoint # clusters, task definitions, services (17-19)
    efs   = local.floci_endpoint # file system for the database files (17)
    elbv2 = local.floci_endpoint # Application Load Balancer (18)
    iam   = local.floci_endpoint # roles and policies (14)
    logs  = local.floci_endpoint # CloudWatch Logs (17, 19)
    s3    = local.floci_endpoint # buckets (13)
    # Bucket tags go through S3 Control, which needs this special address (chapter 5).
    s3control        = "http://localhost.floci.io:4566"
    secretsmanager   = local.floci_endpoint # random password generator (17)
    servicediscovery = local.floci_endpoint # Cloud Map: db.todo.local (17)
    ssm              = local.floci_endpoint # Parameter Store, Run Command (17, 20)
    sts              = local.floci_endpoint # identity check for allowed_account_ids
  }

  # Tags added to every resource, so you can spot what this project made.
  default_tags {
    tags = {
      Project   = "floci-aws-course"
      ManagedBy = "terraform"
    }
  }
}
```

**New file** `envs/local/backend.tf`:

```hcl
# Remote state: keep this environment's state in the bucket made by bootstrap/.
# A backend block cannot use variables or locals (Terraform reads it before anything else),
# so every value is written out in full.

terraform {
  backend "s3" {
    bucket  = "floci-course-tfstate"         # made by bootstrap/
    key     = "envs/local/terraform.tfstate" # path of the state file in the bucket: one per environment
    region  = "us-east-1"
    profile = "floci"

    encrypt      = true # encrypt the state file at rest
    use_lockfile = true # lock with a "<key>.tflock" object while a command runs

    # The backend has its own connection settings, separate from the provider's.
    endpoints = {
      s3  = "http://localhost:4566"
      sts = "http://localhost:4566"
    }
    use_path_style          = true
    skip_metadata_api_check = true
  }
}
```

**New file** `envs/local/variables.tf`:

```hcl
# Inputs of the local environment. Their values are in terraform.tfvars.
# Each chapter adds the variables it needs at the end of this file.

variable "name" {
  description = "Prefix for resource names, e.g. todo"
  type        = string
}
```

**New file** `envs/local/terraform.tfvars`:

```hcl
# Values for the local environment. Terraform loads this file automatically.

name = "todo"
```

**New file** `envs/local/main.tf`:

```hcl
# The local (Floci) environment. Each chapter adds one module block below.
```

**New file** `envs/local/outputs.tf`:

```hcl
# Printed after `terraform apply` and available with `terraform output`.
# Each chapter adds its outputs below.
```

Now `init`. This time it also sets up the **backend**:

```powershell
terraform init
```

```
Initializing the backend...

Successfully configured the backend "s3"! Terraform will automatically
use this backend unless the backend configuration changes.

Initializing provider plugins...
- Finding hashicorp/aws versions matching "6.74.0"...
- Installing hashicorp/aws v6.74.0...
- Installed hashicorp/aws v6.74.0 (unauthenticated)
...
Terraform has been successfully initialized!
```

```powershell
terraform plan
```

```
No changes. Your infrastructure matches the configuration.
```

Nothing to build yet, and that's right. The interesting part is where the state went.

**Check it:**

```powershell
Get-ChildItem terraform.tfstate -ErrorAction Ignore     # nothing: no local state file
aws s3 ls s3://floci-course-tfstate --recursive
```

Both commands print nothing.

There's no `terraform.tfstate` in the folder, and the bucket doesn't hold one yet either: Terraform only writes state once something exists. After chapter 11's `apply` you'll find `envs/local/terraform.tfstate` in the bucket. (`.terraform\terraform.tfstate` in your folder is **not** the state: it only records which backend this folder uses.)

## 10.8 Troubleshooting

| You see | Why | Fix |
|---|---|---|
| `Error: Failed to get existing workspaces: ... NoSuchBucket` during `init` | The state bucket doesn't exist yet | Run section 10.6 first |
| `Backend configuration changed` | You edited `backend.tf` after `init` | `terraform init -reconfigure` |
| `Error acquiring the state lock` | Another terraform command is running in this folder, or one was killed half-way | Wait for it. If none is running, `terraform force-unlock <ID>` with the ID from the message |
| `Variables not allowed` in `backend.tf` | Backend blocks can't use `var.` or `local.` | Write the values out in full |
| `No valid credential sources found` | The window isn't pointed at Floci, or the `floci` profile is missing | `. .\floci\env.ps1` from the repo root; chapter 0.4 |

Next: [Chapter 11: The network](11-network.md).
