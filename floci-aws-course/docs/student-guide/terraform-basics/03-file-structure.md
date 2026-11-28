# Chapter 3: File structure and the terraform block

Lab folder: `labs/terraform-basics/03-file-structure`

## 3.1 One folder = one configuration

Terraform reads **every `.tf` file in the current folder** and treats them as one big file.

- File names don't matter to Terraform. They are for humans.
- The order of blocks doesn't matter either. Terraform works out the order from the references.
- Sub-folders are **not** read. (A sub-folder can be a *module*, which is a later topic.)

So you can put everything in `main.tf` (as in lab 01), but real projects split it by purpose:

```
03-file-structure/
├── versions.tf      the terraform block: Terraform and provider versions
├── providers.tf     provider blocks: how to connect
├── main.tf          resources (big projects: network.tf, storage.tf, iam.tf ...)
├── outputs.tf       output blocks
│
│   created by Terraform, never edit or commit:
├── .terraform/              downloaded providers
├── terraform.tfstate        the state
├── terraform.tfstate.backup the previous state
│
│   created by Terraform, DO commit:
└── .terraform.lock.hcl      exact provider versions + checksums
```

Other common files you will meet later: `variables.tf` (input variables), `terraform.tfvars` (values for them), `locals.tf` (chapter 7), `data.tf` (chapter 4).

A `.gitignore` for Terraform projects (the course repo already has one):

```gitignore
.terraform/
*.tfstate
*.tfstate.*
*.tfplan
crash.log
```

## 3.2 The terraform block

`versions.tf`:

```hcl
terraform {
  required_version = "~> 1.17.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.74.0"
    }
  }
}
```

The `terraform` block configures **Terraform itself**, not AWS. Only literal values are allowed here (no references or functions).

| Setting | Meaning |
|---|---|
| `required_version` | Which Terraform versions may run this code. With `"~> 1.17.0"`, Terraform 1.18 refuses to run it. |
| `required_providers` | Each provider the code needs: a local name (`aws`), where to get it (`source`), and which versions (`version`). |
| `source = "hashicorp/aws"` | Short for `registry.terraform.io/hashicorp/aws` |

Other settings you will meet later: `backend` (where state is stored, such as an S3 bucket instead of a local file) and `cloud`.

Version constraints are explained in chapter 5.

**Try it:** change `required_version` to `"~> 1.16.0"` and run `terraform plan`. Terraform stops with `Unsupported Terraform Core version`. Change it back.

## 3.3 Run the lab

```powershell
cd labs\terraform-basics\03-file-structure
terraform init
terraform apply
```

It creates three resources:

| Resource | UI |
|---|---|
| `aws_s3_bucket.logs` (`tf-lab03-app-logs`) | **Storage** |
| `aws_s3_bucket_versioning.logs` | **Storage** → click the bucket: **Versioning: Enabled** (lab 01's bucket says Disabled) |
| `aws_cloudwatch_log_group.app` (`/tf-lab03/app`, kept 7 days) | **CloudWatch Logs** → Log groups: **Retention 7** |

`aws_s3_bucket_versioning` is a **separate resource** that configures the bucket. Since AWS provider v4, most bucket settings (versioning, encryption, lifecycle, policy) are their own resources that point at the bucket.

Check versioning from the CLI:

```powershell
aws s3api get-bucket-versioning --bucket tf-lab03-app-logs
```

prints `"Status": "Enabled"`.

The outputs come from `outputs.tf`, even though the resources are in `main.tf`:

```
log_group = "/tf-lab03/app"
logs_bucket = "tf-lab03-app-logs"
```

**Try it:** move the `aws_cloudwatch_log_group` block from `main.tf` into a new file `logs.tf`. Run `terraform plan`: `No changes`. Moving code between files changes nothing.

Clean up:

```powershell
terraform destroy
```

Next: [Chapter 4: Resources and data sources](04-resource-and-data.md).
