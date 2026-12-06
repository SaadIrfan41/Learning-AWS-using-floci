# Part 3 (real AWS): how it was checked

Guide: `docs/student-guide/real-aws/` (README, chapter 1 account setup, chapter 2 deployment). Answer key: `infra-aws/` (`bootstrap/`, `app/`). Date: 2026-12-05. Terraform 1.17.2, AWS provider 6.74.0, AWS CLI 2.42.4.

**Not run against a real AWS account.** The course has no real account, and real AWS keys are never used. Everything below ran on the instructor's machine, offline or against Floci 2.5.0.

## Method

1. `terraform fmt -check` and `terraform validate` on `bootstrap/` and `app/`: pass.
2. Chapter 2's code blocks are generated from `infra-aws/` by `render_guide.py` (template: `02-deploy-the-app.template.md`), so the guide and the answer key can't differ.
3. **Step replay against Floci.** A scratch copy received chapter 2's files in the guide's order (steps 2 to 11, with variables and outputs added block by block as the guide says), plus a test-only `*_override.tf` with Floci endpoints and listener port 8081 (the course's own ALB holds port 80). `terraform apply` after every step. Results: step 2 no changes; steps 3 to 11: 9, 13, 5, 4, 2, 2, 9, 2, 7 resources added (53 in all), matching the guide. `terraform state list`: 58 lines (53 resources + 5 data sources). `terraform destroy`: 53 destroyed.
4. Bootstrap planned against Floci: 4 to add.
5. Secrets: RDS accepted the password stored in `/todoaws/db/password` (psql from Floci's network); the password string is not in `terraform state pull`; the state's `value` and `password` attributes are empty; `value_wo` shows as `(write-only attribute)`.
6. The rendered backend start-up script: LF only, `bash -n` passes, values filled in correctly.
7. The course's Part 2 stack kept running throughout (`/api/ready` answered `ready` after each test).

## What Floci could not test (real AWS only)

- EC2 start-up scripts: Floci instances have no systemd, so `systemctl enable --now docker` fails there. The scripts were not run end to end.
- SSL to RDS (`PGSSLMODE=require`): Floci's RDS proxy breaks SSL; AWS documents `rds.force_ssl = 1` by default for PostgreSQL 15+.
- Security-group enforcement on RDS, the ALB health checks to EC2, Session Manager, `aws login`, ECR pulls by the instance role, IMDSv2 hop limit 2 for the container.
- `aws login` with Terraform: the provider 6.74.0 binary contains the `login_session` setting; not exercised. Chapter 1 gives AWS's documented `credential_process` fallback.

## Sources

AWS CLI sign-in (`aws login`, CLI 2.32.0+), IAM best practices and root user, access keys, Free Tier plans (after 15 July 2025), Budgets templates, RDS PostgreSQL versions and `rds.force_ssl`, EC2 IMDS hop limit for containers, Terraform AWS provider docs for `aws_db_instance` (`password_wo`, `engine_version` prefix with `auto_minor_version_upgrade`) and `aws_instance` (`metadata_options`, `user_data_replace_on_change`). Links are in the chapters.
