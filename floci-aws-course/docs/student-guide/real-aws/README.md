# Part 3: Deploy the todo app on real AWS (EC2 + RDS)

In Part 2 you ran the todo app on Floci, on your laptop. In Part 3 you deploy the same app, from the same GHCR images, to a **real AWS account**, with Terraform. This time the app runs on two **EC2** virtual servers, and the database is **Amazon RDS**, AWS's managed PostgreSQL.

> **Real AWS costs real money.** Everything here is small, and new accounts get credits, but the load balancer, the servers and the database are billed **every hour they exist**. Set up the budget alert in chapter 1, and always finish a session with `terraform destroy`.

## What you build

```
                         Internet
                            │  http://<load balancer address>
                            ▼
                ┌──────────────────────────┐
                │ Application Load Balancer│  public subnets, 2 zones
                └───────┬──────────┬───────┘
                   /    │          │  /api/*
                        ▼          ▼
               ┌────────────┐  ┌────────────┐
               │ EC2        │  │ EC2        │   public subnets, but their
               │ frontend   │  │ backend    │   security groups only let
               │ nginx :80  │  │ FastAPI    │   the load balancer in
               └────────────┘  │ :8000      │
                               └──┬──────┬──┘
                                  │5432  │ HTTPS
                                  ▼      ▼
                     ┌──────────────┐  ┌───────────────────────┐
                     │ RDS          │  │ S3 bucket             │
                     │ PostgreSQL 17│  │ todo-attachments-...  │
                     │ db subnets,  │  │ (private)             │
                     │ no internet  │  └───────────────────────┘
                     └──────────────┘
```

| Piece | AWS service | Why |
|---|---|---|
| Terraform state | S3 | Terraform's memory, safe and shared, with locking |
| Network | VPC | 2 public subnets (load balancer, servers) and 2 private db subnets, in 2 zones |
| Firewalls | Security groups | internet → ALB → servers → database, nothing else |
| Image registry | ECR | Our own copy of the app's images; the servers pull from it with their role |
| Secrets | SSM Parameter Store | The database password and the app's signing key, never in code or state |
| Database | RDS for PostgreSQL | Managed database: AWS patches it, and it lives in subnets with no internet route |
| Servers | EC2 (Amazon Linux 2023) | Each runs Docker and one container of the app |
| Server identities | IAM roles | Pull images, read the two secrets, use the bucket; no access keys on the servers |
| Shell access | SSM Session Manager | A terminal on the servers from the browser, with no SSH port open |
| Front door | Application Load Balancer | One address; sends `/api/*` to the backend and the rest to the frontend |
| Files | S3 | Users' attachments, in a private bucket |

**Why a load balancer?** The app's web page calls its API at `/api` on the *same* address. Something must send `/api/*` to the backend and everything else to the frontend. That's the load balancer's job, exactly as in Part 2.

**Why are the servers in public subnets?** To pull images and reach AWS services they need a way out to the internet. Private subnets would need a NAT gateway, which costs more per hour than everything else here put together. So the servers sit in public subnets with public addresses, but their security groups accept traffic **only from the load balancer**: nobody on the internet can connect to them directly (you prove it in chapter 2). The database stays fully private.

## Chapters

| # | Chapter | You learn |
|---|---|---|
| 1 | [Your AWS account and the AWS CLI](01-account-setup.md) | Create the account, protect the root user, set a budget alert, create your admin user, and log the CLI in (`aws login` or an access key) |
| 2 | [Deploy the todo app](02-deploy-the-app.md) | Build it step by step with Terraform: state bucket, network, firewalls, bucket, registry, secrets, RDS, roles, servers, load balancer. Prove the firewalls. Destroy it all |

## Your project folder

You type the code yourself into `labs\todo-aws`, one step at a time:

```
labs\todo-aws\
├── bootstrap\        step 1: the state bucket (run once per AWS account)
└── app\              steps 2-11: you run terraform here
    └── templates\    the servers' start-up scripts
```

The finished code (the answer key) is in [`infra-aws\`](../../../infra-aws), with the same layout. It was checked with `terraform validate`, and every resource was created and destroyed once against Floci (53 resources) to test the code paths. It has not been run against a real account by the course: if AWS shows you something different from this guide, the AWS console and the AWS docs win.

## What does it cost?

Approximate us-east-1 on-demand prices, for while everything exists. Check the AWS pricing pages for current numbers:

| Resource | Roughly |
|---|---|
| Application Load Balancer | $0.0225 per hour, plus a small charge per use (LCU) |
| Public IPv4 addresses (2 for the load balancer, 1 per server) | $0.005 per hour each |
| 2 × EC2 `t3.micro` | about $0.01 per hour each |
| RDS `db.t4g.micro`, 20 GB gp3 | about $0.02 per hour plus storage |
| ECR, S3, Parameter Store | cents per month at this size |

All together, about **$2 per day** if you leave it running. New accounts receive credits (see chapter 1), so a few lab sessions cost you nothing, as long as you **destroy after every session**.

## Pinned versions

Terraform 1.17.2, AWS provider 6.74.0, AWS CLI 2.42.4 (2.32.0 or newer is needed for `aws login`), Docker Desktop. App images `ghcr.io/saadirfan41/todo-backend:1.0.0` and `todo-frontend:1.0.0`. See [versions.md](../../../versions.md).
