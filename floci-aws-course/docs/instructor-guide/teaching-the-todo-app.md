# Instructor guide: teaching the todo app (Part 2)

This guide is for **you, the instructor**. The student guide ([Part 2](../student-guide/deploy-the-app/README.md), chapters 14 to 25) tells students *what to type*. This guide tells you how to run the lessons: the story to tell, which AWS service comes in when and why, what to show on screen, how to check that everyone is on track, and the mistakes students make most.

The finished code (the answer key) is `infra\`. Your own copy of the stack should be built from it before class, so you can show every step working.

## 1. The story in one minute

Tell students this at the start of chapter 14, with the architecture diagram (`docs/student-guide/deploy-the-app/images/architecture.svg`) on the screen:

> A team has written a todo app: a React web page (**frontend**), a Python API (**backend**) and a **PostgreSQL** database. The developers already publish the app as two container images on **GitHub Container Registry (GHCR)**. Our job is the platform team's job: build its AWS home with Terraform, put the images in our own registry, run them on ECS behind a load balancer, and prove the network only lets through what it should. We never change the app and we never log in to a container.

Two paths explain the whole project. Draw them on the board.

**The path of an image** (chapter 20, then 21 to 23):

```
GitHub Actions ──build──► GHCR (public) ──docker pull──► student laptop ──docker push──► ECR (private, in "our" AWS account) ──pulled by──► ECS task (execution role)
```

**The path of a request** (chapter 22, then 23):

```
browser ─► localhost:8080 ─► ALB (sg-alb) ─┬─ /        ─► frontend task (sg-frontend, app subnets)
                                            └─ /api/*  ─► backend task  (sg-backend,  app subnets) ─┬─► PostgreSQL task (sg-db, db subnets, NACL) via db.todo.local
                                                                                                    └─► S3 bucket todo-attachments (private)
```

Every chapter adds one box or one arrow to these two pictures. Say which one at the start of every chapter.

## 2. Before the first class

**Your machine (the day before):**

- [ ] Floci 2.5.0 and the Floci UI 0.8.0 are running: http://localhost:4566 and http://localhost:4500 answer.
- [ ] Floci has the fixed address: `docker inspect floci --format "{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}"` prints `172.30.0.10`.
- [ ] Terraform 1.17.2, AWS CLI 2.42.4 (see [versions.md](../../versions.md)).
- [ ] The GHCR images can be pulled **without logging in** (log out first to be sure: `docker logout ghcr.io`):

  ```powershell
  docker pull ghcr.io/saadirfan41/todo-backend:1.0.0
  docker pull ghcr.io/saadirfan41/todo-frontend:1.0.0
  ```

- [ ] Your own stack is built from `infra\` and the smoke test passes (`.\scripts\smoke-test.ps1`: `All checks passed`). Destroy it again if you want to build it live with the class.
- [ ] Ports 4566, 4500 and 8080 are free on your machine (nothing else is using them).

**Send students (a week before):**

- [ ] Finish Part 1, **including chapters 10 to 13** (variables, collections, modules, remote state). Part 2 assumes all four.
- [ ] Destroy every Part 1 lab (`terraform destroy` in each lab folder).
- [ ] Docker Desktop with about 10 GB free disk space; the course repository cloned; the `floci` profile set up (Part 1, chapter 0).

**Rule to repeat in every class:** `terraform destroy` **before** stopping Floci or shutting the laptop down (chapter 25.4). Running tasks left behind by a stopped Floci block the next `destroy`.

## 3. Suggested session plan

About 6 sessions of 2 to 2.5 hours. Merge or split as your class needs.

| Session | Chapters | Outcome students can show you |
|---|---|---|
| 1 | 14, 15 | State bucket exists; `envs/local` keeps its state in S3; VPC with 6 subnets in the UI |
| 2 | 16, 17, 18 | NACL on the db subnets; a private, versioned bucket; two roles, tested with `use-role.ps1` |
| 3 | 19, 20 | Four security groups chained; the two images **pulled from GHCR and pushed to ECR** |
| 4 | 21, 22 | PostgreSQL running on ECS; an ALB that answers 503 (no targets yet) |
| 5 | 23 | **The app works in the browser**; smoke test 27/27; security groups proven both ways |
| 6 | 24, 25 | EC2 side lab with outbound rules; everything destroyed and rebuilt from code |

## 4. Chapter by chapter

For each chapter: **why** it exists, the **services** and why we use them, what **students do**, what you **show**, the **checkpoint** before moving on, and the **pitfalls** to warn about.

### Chapter 14: the project and its remote state

- **Why:** a real project is many files, many people and one source of truth. State must not live on one laptop.
- **Services:** **S3** holds the Terraform state file; **STS** confirms which account we are in (`000000000000`, Floci's).
- **Students do:** read the architecture; create `bootstrap/` (the state bucket with versioning, encryption, Block Public Access and `prevent_destroy`); create an empty `envs/local` with an S3 backend and `use_lockfile`.
- **Show:** the diagram; then **Storage** → `floci-course-tfstate` and the `.tfstate` object appearing after the first `apply`.
- **Explain:** the chicken-and-egg: the bucket that holds the state can't keep its own state in itself, so `bootstrap/` keeps a small local state. Compare with chapter 13, where the bucket used `force_destroy` because it was a lab; this one is protected.
- **Checkpoint:** `terraform init` in `envs/local` says `Successfully configured the backend "s3"`.
- **Pitfalls:** `NoSuchBucket` at `init` (bootstrap not applied yet); running commands in the wrong folder.

### Chapter 15: the network

- **Why:** everything with an IP address lives in a network you design.
- **Services:** **VPC**, **subnets** in two **Availability Zones** (public, app, db), **internet gateway** for the public subnets, **NAT gateway** so private subnets can reach out but not be reached, **route tables**.
- **Students do:** write their first module, `modules/network`, and call it with a **map of subnets** (`for_each`, chapter 11).
- **Show:** **Networking** → `todo-vpc` 10.0.0.0/16, six subnets, two route tables.
- **Explain:** two AZs = survive one data centre failing; public vs private is decided by the **route**, not by the subnet's name.
- **Checkpoint:** 18 resources created.
- **Pitfalls:** overlapping CIDRs (validation catches some); forgetting to add the module's outputs.

### Chapter 16: a network ACL for the database

- **Why:** defence in depth: a subnet-wide rule set in front of the database, in addition to security groups.
- **Services:** **VPC network ACLs**.
- **Students do:** write the NACL with numbered allow rules, ephemeral return ports, and a test switch (`deny` rule on/off with a variable).
- **Explain:** NACL = **stateless** (return traffic needs its own rule), applies to the whole subnet, rules in number order. Security group = **stateful**, applies to one network interface.
- **Be honest:** on Floci the NACL is **stored but not enforced**, and the UI has no NACL page. Students check it with the AWS CLI. This is the place to say "this would block traffic on real AWS".
- **Pitfalls:** forgetting the ephemeral port range for replies.

### Chapter 17: a private bucket for uploads

- **Why:** users attach files to todos; the backend keeps them in S3.
- **Services:** **S3** with versioning, encryption, object ownership and **Block Public Access**.
- **Students do:** the `storage` module, then prove with `curl` that an **anonymous** request gets **403**, and that a public bucket policy is rejected.
- **Show:** **Storage** → `todo-attachments`, versioning Enabled, the tags.
- **Checkpoint:** the anonymous `curl` gets 403; the public policy is refused.

### Chapter 18: IAM roles for the containers

- **Why:** code on AWS never carries long-term keys. Each task gets short-lived credentials from a role.
- **Services:** **IAM** (roles, trust policies, permission policies) and **STS** (assume a role).
- **Students do:** two kinds of role: the **execution role** `todo-ecs-task-execution`, shared by all tasks (ECS uses it to pull the image from ECR and write logs), and the **task role** `todo-backend-task` (the backend uses it to reach S3; the frontend and database make no AWS calls, so they have none). Then `scripts\use-role.ps1` makes their PowerShell window *become* the role, and they watch allowed and denied calls. Then they change the role by hand and let `terraform apply` repair the drift.
- **Explain:** trust policy = *who may wear the role*; permission policy = *what the wearer may do*. The execution role is the link to chapter 20: it is what lets ECS pull our image from ECR.
- **Pitfalls:** forgetting to leave the role: every later command is denied until `. .\scripts\use-role.ps1 -Reset`; the UI shows the trust policy but not inline policies (use `aws iam get-role-policy`).

### Chapter 19: security groups

- **Why:** the firewall students will use most. Each tier accepts traffic **only from the tier in front of it**.
- **Services:** **VPC security groups**: `sg-alb` ← internet on 80; `sg-frontend` ← `sg-alb`; `sg-backend` ← `sg-alb`; `sg-db` ← `sg-backend` on 5432.
- **Students do:** write the four groups with SG-to-SG rules, and the **FLOCI ONLY** rule.
- **Explain the FLOCI ONLY rule carefully** (19, "Why the FLOCI ONLY rule"): Floci's load balancer runs inside the Floci container, which is in no security group, so a rule from `172.30.0.10/32` lets it reach the tasks. On AWS you would leave it out. It is the only Floci-specific setting in the app.
- **Show:** **Networking** → `todo-sg-db`: one rule, TCP 5432, source `sg-backend`.
- **Checkpoint:** nothing to test yet; the proof comes in chapter 23. Tell students so: "today we write the rules, in session 5 we attack them".

### Chapter 20: the image registry (GHCR → ECR)

This is the chapter that answers "where does the app come from?". Teach it slowly.

- **Why:** ECS runs **images**. On AWS, the images a service runs should come from a private registry in **your own account**: **ECR**.
- **Services:** **ECR** (Elastic Container Registry); **GHCR** as the place the developers publish.
- **Why not run straight from GHCR?** Ask the class first. Then: (1) the account controls its own copy, and a deleted or changed upstream image can't break production; (2) ECS pulls with the **execution role** (chapter 18), so no registry passwords to manage; (3) tasks in private subnets pull from inside AWS; (4) **immutable tags** mean `1.0.0` can never be overwritten; (5) scanning and lifecycle rules (cleanup of old images) apply to your copy.
- **Students do, step by step:**
  1. Write `modules/registry`: one repository per image, `IMMUTABLE` tags, scan on push, a lifecycle policy. `terraform apply`.
  2. **Pull** the published images from GHCR (no login, they are public) and give them short local names (20.4, way A):

     ```powershell
     docker pull ghcr.io/saadirfan41/todo-backend:1.0.0
     docker pull ghcr.io/saadirfan41/todo-frontend:1.0.0
     docker tag ghcr.io/saadirfan41/todo-backend:1.0.0 todo-backend:1.0.0
     docker tag ghcr.io/saadirfan41/todo-frontend:1.0.0 todo-frontend:1.0.0
     ```

  3. **Log in to ECR** and **push** (20.5), in `labs\todo-app\envs\local`:

     ```powershell
     $repos = terraform output -json ecr_repository_urls | ConvertFrom-Json
     aws ecr get-login-password | docker login --username AWS --password-stdin localhost:4566
     docker tag todo-backend:1.0.0 "$($repos.'todo-backend'):1.0.0"
     docker push "$($repos.'todo-backend'):1.0.0"
     docker tag todo-frontend:1.0.0 "$($repos.'todo-frontend'):1.0.0"
     docker push "$($repos.'todo-frontend'):1.0.0"
     ```

  4. Check with `aws ecr describe-images --repository-name todo-backend` and in the UI (**ECR** → repository → **JSON** tab).
  5. **Try it (20.6):** push `1.0.0` again with different contents and watch ECR refuse it (immutable tag).
- **Explain:** an image is a name pointing at layers; `docker tag` adds a second name (the ECR address), `docker push` uploads it. The **digest** (`sha256:…`) is a fingerprint of the contents: the digest in ECR is the same as on GHCR, proof that it is the same image.
- **Where it connects:** in chapters 21 and 23 the task definitions name `<ECR URL>:${var.app_version}` (`app_version = "1.0.0"` in `terraform.tfvars`). ECS uses the execution role to pull it.
- **Way B** (build from `app\` with `docker build`) is only for a class without internet access to GHCR.
- **Checkpoint:** both repositories list one image with tag `1.0.0`.
- **Pitfalls:** `denied` from ghcr.io (a typo in the name); `no basic auth credentials` at push (the ECR login was skipped or ran in another window); pushing before `terraform apply` created the repository.

### Chapter 21: the database on ECS

- **Why:** the first container on AWS, and the parts every ECS service needs.
- **Services:** **ECS** (cluster, task definition, service), **SSM Parameter Store** (the database password, a SecureString), **EFS** (a shared disk that outlives the container), **Cloud Map** (private DNS: `db.todo.local`), **CloudWatch Logs**.
- **Students do:** the cluster and database modules; the password comes from an **ephemeral** resource and is written with `value_wo`, so it never reaches the state (chapter 13 in practice).
- **Show:** **ECS** → `todo` → `todo-db`: 1/1 running; the task's IP in a db subnet with `sg-db`; the log group; the state file has no password in it.
- **Try it (21.7):** stop the task; ECS starts a new one; the data is still there (`Skipping initialization` in the logs) because it lives on EFS.
- **Pitfalls:** `Invalid for_each argument` if subnet IDs are used as keys (the module takes a map with fixed keys); Floci shows container health as `UNKNOWN` (it doesn't run health checks).

### Chapter 22: the load balancer

- **Why:** one public address that routes by path and only sends traffic to healthy tasks.
- **Services:** **Elastic Load Balancing**: an **Application Load Balancer**, a listener on port 80 (published at `localhost:8080`), two **target groups**, a path rule `/api/*` → backend, health checks.
- **Show:** `curl.exe -s -o NUL -w "HTTP %{http_code}`n" http://localhost:8080/` prints **HTTP 503**: the ALB works, but no targets are registered yet. Ask students to predict it before running.
- **Checkpoint:** `todo-alb` is active in the UI and answers 503.

### Chapter 23: the app goes live

- **Why:** the payoff. Everything comes together.
- **Services:** **ECS** services for backend and frontend, registered in the target groups; everything from before.
- **Students do:** the two service modules; `terraform apply`; wait until both target groups say `healthy` (about 20 seconds); then:
  1. open **http://localhost:8080**, sign up, add todos, upload a file, sign up as a second user and see the first user's todos are hidden;
  2. run `.\scripts\smoke-test.ps1`: 27 checks, `All checks passed`;
  3. **prove the security groups** with `.\scripts\sg-probe.ps1`: frontend → backend **BLOCKED**, frontend → db **BLOCKED**, backend → db **ALLOWED**;
  4. remove the db rule (`-var=db_allow_backend=false`): the probe is now BLOCKED, **but the app still works**. Ask why. (Security groups are stateful: existing connections stay open.) Put the rule back.
- **Show, while they click:** **ECS** (three services 1/1), **CloudWatch Logs** `/todo/backend` (one JSON line per request), **Storage** (the uploaded file), **ELB** (two healthy targets). Trace one click along the request path on the board.
- **Pitfalls:** running the smoke test before targets are healthy (502s); services stuck at 0 running = images not pushed or wrong tag (back to chapter 20).

### Chapter 24: side lab, a virtual server (EC2)

- **Why:** EC2 is the most basic compute service, and the easiest place to learn **outbound** rules.
- **Services:** **EC2** (instance, AMI, user data), **SSM Run Command** (commands without SSH), security-group **egress** rules.
- **Students do:** start one `t3.micro`, run checks with `.\scripts\ec2-lab-check.ps1`, open outbound HTTP (exercise 1), then see that a connection needs **both** the sender's outbound rule and the receiver's inbound rule (exercise 2). Switch the lab off.
- **Pitfalls:** user data takes 2 to 3 minutes on Floci: run the checks after that. Inbound rules for traffic *from* EC2 never match on Floci (it sends EC2 traffic from a hidden address); chapter 24 explains it.

### Chapter 25: tear it down; Floci vs AWS

- **Why:** infrastructure as code means you can delete everything and get it back exactly.
- **Students do:** `terraform destroy`; check in the UI that only the default VPC and the state bucket remain; build it again (`terraform apply`, push the images again, smoke test).
- **Discuss:** the table in 25.5: what behaved like AWS and what didn't. Ask: "what would change to run this on a real AWS account?" (a real state bucket; remove the FLOCI ONLY rule and the Floci endpoints; the cost of NAT, ALB and Fargate).

## 5. Releasing a new app version (optional demo)

To show how a release flows, from your machine:

1. Change the app, commit, and push a new tag: `git tag v1.0.1` then `git push origin v1.0.1`.
2. The **Publish app images** workflow (`.github/workflows/publish-images.yml`) builds both images and pushes `ghcr.io/saadirfan41/todo-*:1.0.1` to GHCR.
3. Students pull `1.0.1`, push it to ECR (chapter 20 steps, new tag), set `app_version = "1.0.1"` in `terraform.tfvars`, and run `terraform apply`. ECS rolls the services to the new task definition.

It shows why tags are immutable: `1.0.0` is still in ECR, so going back is one variable change.

## 6. Problems you'll see in class

| Symptom | Cause | Fix |
|---|---|---|
| `NoSuchBucket` at `init` | Bootstrap not applied | Chapter 14.4 first |
| `Error acquiring the state lock` | Another `terraform` running, or one was interrupted | Wait; if nothing runs, `terraform force-unlock <ID>` |
| `Invalid for_each argument` | Keys depend on IDs not known until apply | Use fixed keys (chapter 11) |
| Services 0 running | Images not in ECR, or a different tag | Chapter 20.5; check `app_version` |
| 502 from the app | Targets not healthy yet | Wait 20 s, check the target groups |
| 503 from the app | No targets registered | Chapter 23 not applied, or services stopped |
| `DependencyViolation` on destroy | Floci was stopped while tasks ran | Chapter 25.4 and 25.6 |
| Student's code differs from the guide | Typo | Compare the file with the same file in `infra\` |

## 7. Questions to close Part 2

1. Why do the images go into ECR when they are already on GHCR?
2. Which role pulls the image, and which role does the app use?
3. Name every security group a request crosses from the browser to the database.
4. You removed the database rule but the app kept working. Why?
5. Why does the state bucket use `prevent_destroy`, and why does bootstrap keep a local state?
6. Which three things in this project are only there because of Floci?
