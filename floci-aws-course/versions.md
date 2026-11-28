# Pinned versions

The course has been tested only with these versions on **native Windows 11 (PowerShell)**. Do not use `latest`.

| Tool | Version | Student install command | Checked |
|---|---|---|---|
| Floci | 2.5.0 (released 2026-11-15), digest `sha256:a0fbf944d7f338cc0856f1ef83831ea749ff2be71956eb7a7fce08fc21458e19` | `floci/floci:2.5.0` (pulled by `docker compose`) | 2026-11-26 |
| Floci UI | 0.8.0 (released 2026-11-24), digest `sha256:834372c0690040d7894c7fbdbe298e6bb9f20a56343572f52cec0e2009de96a2` | `floci/floci-ui:0.8.0` (pulled by `docker compose`, opened at http://localhost:4500) | 2026-11-26 |
| Terraform | 1.17.2 (SHA256 checked against HashiCorp SUMS) | `winget install --id Hashicorp.Terraform --version 1.17.2 -e` | 2026-11-26 |
| Terraform AWS provider | 6.74.0 | pinned in `providers.tf` | 2026-11-26 |
| AWS CLI v2 | 2.42.4 | `msiexec /i https://awscli.amazonaws.com/AWSCLIV2-2.42.4.msi` | 2026-11-26 |
| Docker Desktop engine | 29.9.2 (WSL2 backend, Linux containers, rootful) | docker.com installer | 2026-11-26 |
| Docker Compose | v5.1.4 | bundled with Docker Desktop | 2026-11-26 |
| Windows PowerShell | 5.1 | built in | 2026-11-26 |
| Windows | 11 (agent: Home 10.0.26300) | â€” | 2026-11-26 |

Docker Desktop still uses WSL2 under the hood to run its Linux VM. Students do not open a Linux shell.

## Container images used by the infrastructure

| Image | Version | Used in | Checked |
|---|---|---|---|
| Postgres (official, Alpine) | `public.ecr.aws/docker/library/postgres:17.12-alpine` (17-alpine pointed here on 2026-11-27). Major 17 chosen over 18: the 18 images changed the data-directory layout most guides still describe | Step 11 database task | 2026-11-27 |

App library versions are added in Phase A (Section 4A of the plan).

