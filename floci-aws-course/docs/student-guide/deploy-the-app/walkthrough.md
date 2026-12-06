# The todo app project, step by step

This page is the map of Part 2. It tells the story of the project from an empty folder to a working app in your browser. Each step says **what** we add, **why** we need it, the **one idea** in its code, and **how you know it worked**. The full code for each step is in its chapter (linked at the end of every step), and you type it into `labs\todo-app` one chapter at a time.

Read this page once before chapter 14, and come back to it whenever you want to see where you are.

The code on this page is shortened to show the idea. **Don't copy it into your project:** type the full files from the chapters.

## The app we are going to deploy

The **todo app** has three parts:

- a **frontend**: a React web page, served by nginx on port 80;
- a **backend**: a Python API (FastAPI) on port 8000;
- a **database**: PostgreSQL.

Users sign up, add todos and attach files (images, PDFs). The files go to an S3 bucket.

The developers already package the app as two **container images** and publish them on GitHub Container Registry (GHCR):

```
ghcr.io/saadirfan41/todo-backend:1.0.0
ghcr.io/saadirfan41/todo-frontend:1.0.0
```

**Our job is the platform team's job:** build the AWS home for these images with Terraform, run them, and prove the network only lets through what it should. We never change the app's code and we never log in to a container.

## Where we are going

![What you build in Part 2](images/architecture.svg)

Two paths explain the whole project. Every step below adds one piece to one of them.

**The path of a request:**

```
browser → http://localhost:8080 → load balancer ─┬─ /        → frontend task
                                                 └─ /api/*   → backend task ─┬─→ PostgreSQL task
                                                                             └─→ S3 bucket (files)
```

**The path of an image:**

```
GHCR (public) → docker pull → your laptop → docker push → ECR (our private registry) → ECS runs it
```

## The steps at a glance

| Step | We add | AWS service | Chapter |
|---|---|---|---|
| 1 | A place to keep Terraform's memory (state) | S3 | 14 |
| 2 | The network | VPC | 15 |
| 3 | A second firewall around the database subnets | VPC network ACL | 16 |
| 4 | A private bucket for uploaded files | S3 | 17 |
| 5 | Identities for the containers | IAM | 18 |
| 6 | Firewalls for each tier | Security groups | 19 |
| 7 | Our own image registry, with the app's images in it | ECR | 20 |
| 8 | The database | ECS, EFS, SSM, Cloud Map, CloudWatch Logs | 21 |
| 9 | The front door | Application Load Balancer | 22 |
| 10 | The app itself, then proof the firewalls work | ECS | 23 |
| 11 | Side lab: a virtual server | EC2 | 24 |
| 12 | Delete everything, and build it again | — | 25 |

Before you start: Part 1 is finished (including chapters 10 to 13: variables, collections, modules and remote state), Floci is running, and every PowerShell window has run `. .\floci\env.ps1`.

---

## Step 1: A place for Terraform's state

**What we add:** an S3 bucket that holds Terraform's state file, and an empty project that keeps its state there.

**Why:** the state is Terraform's memory of what it built. On one laptop it can be lost, and two people can't share it. A bucket keeps it safe, versioned and shared, and a lock file stops two `terraform apply` runs from colliding.

**The idea in code:** two folders. `bootstrap\` creates the bucket (and keeps its own small state locally, because the bucket can't hold the state of the thing that creates it). `envs\local\` points at the bucket:

```hcl
terraform {
  backend "s3" {
    bucket       = "floci-course-tfstate"
    key          = "envs/local/terraform.tfstate"
    use_lockfile = true # a .tflock object while a command runs
    # ... region, profile and encryption: see chapter 14
  }
}
```

The bucket itself is protected with `lifecycle { prevent_destroy = true }`, because this state must last.

**You know it worked when:** `terraform init` in `envs\local` says `Successfully configured the backend "s3"!`, and after the first apply the Floci UI shows the state file in **Storage** → `floci-course-tfstate`.

→ [Chapter 14](14-project-setup.md)

## Step 2: The network

**What we add:** a VPC (`10.0.0.0/16`) with six subnets in two Availability Zones: two **public** (load balancer, NAT gateway), two **app** (frontend and backend) and two **db** (database). Plus an internet gateway, a NAT gateway and route tables.

**Why:** everything that has an IP address lives in a network you design. Two zones mean one data centre can fail and the app keeps running. A subnet is "public" only because its route table sends traffic to the internet gateway.

**The idea in code:** this is your first module, and it creates all six subnets from one map in `terraform.tfvars`:

```hcl
resource "aws_subnet" "this" {
  for_each = var.subnets # "public-a", "app-a", "db-a", ...

  vpc_id                  = aws_vpc.this.id
  cidr_block              = each.value.cidr
  availability_zone       = each.value.az
  map_public_ip_on_launch = each.value.tier == "public"
}
```

**You know it worked when:** the Floci UI shows `todo-vpc` under **Networking**, with six subnets and two route tables.

→ [Chapter 15](15-network.md)

## Step 3: A second firewall for the database subnets

**What we add:** a network ACL on the two db subnets.

**Why:** defence in depth. A network ACL guards a whole subnet and is **stateless**: replies need their own rule (the "ephemeral ports"). A security group (step 6) guards one network card and is **stateful**. Real systems use both.

**The idea in code:** numbered rules, checked from the lowest number up, plus a switch variable that adds a test DENY rule so you can watch rule order work.

**You know it worked when:** `aws ec2 describe-network-acls` lists the rules. (Floci stores the ACL but doesn't enforce it, and the UI has no page for it. The chapter says where real AWS would differ.)

→ [Chapter 16](16-nacl.md)

## Step 4: A private bucket for uploaded files

**What we add:** the `todo-attachments` bucket: versioned, encrypted and closed to the public.

**Why:** the backend stores users' files here. A bucket that leaks files is one of the most common cloud mistakes, so we close it on purpose:

```hcl
resource "aws_s3_bucket_public_access_block" "attachments" {
  bucket                  = aws_s3_bucket.attachments.id
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}
```

**You know it worked when:** an anonymous `curl` to the bucket gets **403 Forbidden**, and a public bucket policy is refused.

→ [Chapter 17](17-storage.md)

## Step 5: Identities for the containers

**What we add:** two IAM roles. The **task execution role** lets ECS pull our images and write logs. The **task role** `todo-backend-task` lets the backend read and write the attachments bucket, and nothing else.

**Why:** code on AWS never carries long-term keys. A running container receives short-lived credentials from its role, and the role's policy says exactly what it may do (least privilege).

**The idea in code:** every role has two halves. The **trust policy** says *who may use the role*:

```hcl
data "aws_iam_policy_document" "ecs_tasks_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}
```

The **permission policy** says *what it may do* (here: the attachments bucket only).

**You know it worked when:** `. .\scripts\use-role.ps1 todo-backend-task` makes your window "become" the backend role: uploading to the attachments bucket is allowed, while reading another bucket or listing VPCs is denied. Undo with `. .\scripts\use-role.ps1 -Reset`.

→ [Chapter 18](18-iam.md)

## Step 6: Firewalls for each tier

**What we add:** one security group per tier, chained so each tier accepts traffic **only from the tier in front of it**:

```
internet → sg-alb (80) → sg-frontend (80)
                       → sg-backend (8000) → sg-db (5432)
```

**Why:** if one part is broken into, it still can't reach what it has no business reaching. The frontend, for example, can never talk to the database.

**The idea in code:** a rule that points at **another security group**, not at an IP address. Whatever task wears `sg-backend` may connect, wherever it runs:

```hcl
resource "aws_vpc_security_group_ingress_rule" "db_from_backend" {
  security_group_id            = aws_security_group.db.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = aws_security_group.backend.id
}
```

One rule exists only because of Floci: Floci's load balancer runs inside the Floci container, which wears no security group, so a rule marked **FLOCI ONLY** lets in Floci's fixed address `172.30.0.10/32`. On real AWS you leave it out.

**You know it worked when:** the UI shows `todo-sg-db` with one inbound rule on 5432. The real proof comes in step 10.

→ [Chapter 19](19-security-groups.md)

## Step 7: Our own image registry (GHCR → ECR)

**What we add:** two private ECR repositories, `todo-backend` and `todo-frontend`, and the app's images inside them.

**Why:** on AWS, ECS should run images from a registry in **your own account**. Your copy can't change or disappear when someone else's changes, ECS pulls it with the execution role from step 5 (no registry passwords), and **immutable tags** mean `1.0.0` always means exactly the same image.

**Do it in three moves:**

1. `terraform apply` creates the two repositories.
2. **Pull** the published images from GHCR (public, no login needed) and give them short names:

   ```powershell
   docker pull ghcr.io/saadirfan41/todo-backend:1.0.0
   docker pull ghcr.io/saadirfan41/todo-frontend:1.0.0
   docker tag ghcr.io/saadirfan41/todo-backend:1.0.0 todo-backend:1.0.0
   docker tag ghcr.io/saadirfan41/todo-frontend:1.0.0 todo-frontend:1.0.0
   ```

3. **Log in to ECR and push** (in `labs\todo-app\envs\local`):

   ```powershell
   $repos = terraform output -json ecr_repository_urls | ConvertFrom-Json
   aws ecr get-login-password | docker login --username AWS --password-stdin localhost:4566
   docker tag todo-backend:1.0.0 "$($repos.'todo-backend'):1.0.0"
   docker push "$($repos.'todo-backend'):1.0.0"
   docker tag todo-frontend:1.0.0 "$($repos.'todo-frontend'):1.0.0"
   docker push "$($repos.'todo-frontend'):1.0.0"
   ```

**You know it worked when:** `aws ecr describe-images --repository-name todo-backend` shows tag `1.0.0`. Pushing `1.0.0` again with different contents is refused: that's the immutable tag at work.

→ [Chapter 20](20-ecr.md)

## Step 8: The database

**What we add:** an ECS **cluster** named `todo`, and PostgreSQL running in it as a service, with:

- a **task definition** (which image, how much CPU and memory, which settings);
- a **password** stored in SSM Parameter Store as a SecureString;
- an **EFS** disk, so the data outlives the container;
- a **DNS name**, `db.todo.local` (Cloud Map), so the backend can find it;
- a **log group** in CloudWatch Logs.

**Why:** this is your first container on AWS, and it uses almost every part a containerised service needs.

**The idea in code:** the password never appears in your code, your plan or your state file. Terraform asks AWS for a random one (an *ephemeral* resource) and writes it to SSM as a *write-only* value, as in Part 1's chapter 13:

```hcl
ephemeral "aws_secretsmanager_random_password" "db" {
  password_length     = 32
  exclude_punctuation = true
}
```

**You know it worked when:** the UI shows `todo` → `todo-db` with 1 of 1 task running, and the database's log says it is ready. Stop the task: ECS starts a new one, and the data is still there.

> **Why not Amazon RDS?** On real AWS most teams would use RDS, AWS's managed database service. The course tested RDS on Floci 2.5.0: it works, but only with SSL turned off (`PGSSLMODE=disable` on the backend), and its security group isn't enforced, so the step 10 proof (frontend → database **BLOCKED**) would fail. Running PostgreSQL on ECS keeps that proof real, and teaches you ECS twice.

→ [Chapter 21](21-database.md)

## Step 9: The front door

**What we add:** an Application Load Balancer with one listener (published at http://localhost:8080) and two target groups. One rule sends `/api/*` to the backend; everything else goes to the frontend.

**Why:** the app needs **one** address. The frontend calls the API at the relative path `/api`, so the browser, the frontend and the backend all meet at the same address, and the load balancer only sends traffic to tasks that pass their health checks.

**The idea in code:** a path rule:

```hcl
resource "aws_lb_listener_rule" "path" {
  for_each     = var.path_rules # { backend = ["/api/*"] }
  listener_arn = aws_lb_listener.http.arn

  condition {
    path_pattern {
      values = each.value
    }
  }
  # action: forward to that tier's target group
}
```

**You know it worked when:** http://localhost:8080 answers **503**. That's correct: the door works, but nobody is behind it yet. Predict it before you try.

→ [Chapter 22](22-loadbalancer.md)

## Step 10: The app goes live

**What we add:** the backend and frontend as ECS services, in the app subnets, registered with the load balancer. The images come from ECR (step 7), the backend's identity from IAM (step 5), the database address from Cloud Map (step 8).

**The idea in code:** a service keeps N copies of a task running and puts each one behind the load balancer:

```hcl
resource "aws_ecs_service" "backend" {
  name            = "todo-backend"
  task_definition = aws_ecs_task_definition.backend.arn
  launch_type     = "FARGATE"
  desired_count   = 1

  network_configuration {
    subnets          = var.subnet_ids # the app subnets
    security_groups  = [var.security_group_id]
    assign_public_ip = false # only the load balancer is public
  }

  load_balancer {
    target_group_arn = var.target_group_arn
    container_name   = "backend"
    container_port   = 8000
  }
}
```

**Then use it and prove it:**

1. Wait until both target groups say `healthy` (about 20 seconds).
2. Open **http://localhost:8080**. Sign up, add todos, attach a file. Sign up as a second user: the first user's todos are hidden.
3. Run `.\scripts\smoke-test.ps1`: 27 checks, `All checks passed`.
4. Prove the firewalls with `.\scripts\sg-probe.ps1`:
   - frontend → backend: **BLOCKED**
   - frontend → database: **BLOCKED**
   - backend → database: **ALLOWED**
5. Remove the database rule (`terraform apply "-var=db_allow_backend=false"`). The probe now says BLOCKED, but the app **still works**. Why? Security groups are stateful: connections that were already open stay open. Put the rule back with `terraform apply`.

**You know it worked when:** you can trace one click from the browser to the database and the bucket, and name every security group it crosses.

→ [Chapter 23](23-services.md)

## Step 11 (side lab): A virtual server

**What we add:** one EC2 instance (Amazon Linux 2023), switched on with a variable.

**Why:** EC2 is AWS's most basic compute service, and the clearest place to learn **outbound** rules. You run commands on it without SSH (SSM Run Command), then open and close outbound rules and watch connections change. A connection needs both the sender's outbound rule and the receiver's inbound rule.

**You know it worked when:** `.\scripts\ec2-lab-check.ps1` reports what the instance can and can't reach, and the answers change when you change the rules. Switch the lab off at the end.

→ [Chapter 24](24-ec2-lab.md)

## Step 12: Delete everything, and build it again

**What we do:** `terraform destroy`, check the Floci UI is empty again (only the default VPC and the state bucket remain), then `terraform apply`, push the images again, and run the smoke test.

**Why:** this is the promise of infrastructure as code. The code, not the clicks, is the source of truth. If it's all in code, you can always get it back exactly.

**Always:** `terraform destroy` **before** you stop Floci or shut your laptop down. Tasks left running when Floci stops block the next `destroy`.

→ [Chapter 25](25-teardown.md)

---

## Check yourself

When you've finished, you should be able to answer these without looking:

1. Why do the images go into ECR when they are already on GHCR?
2. Which role pulls the image, and which role does the app use?
3. Name every security group a request crosses from the browser to the database.
4. You removed the database rule, but the app kept working. Why?
5. Why does the state bucket use `prevent_destroy`, and why does `bootstrap` keep a local state?
6. Which settings in this project exist only because we run on Floci?
