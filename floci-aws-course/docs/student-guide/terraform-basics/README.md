# Terraform basics with Floci

Learn Terraform by building real AWS resources on your own laptop. **Floci** emulates AWS locally, so nothing costs money and nothing can leak to a real AWS account. The **Floci UI** (http://localhost:4500) works like a small AWS Console: after every `terraform apply`, open it and watch your resources appear. After every `terraform destroy`, watch them disappear.

Everything here runs in **Windows PowerShell** on Windows 11. You never open a Linux shell and you never go inside a container.

## Chapters

| # | Chapter | You learn | Lab folder |
|---|---|---|---|
| 0 | [Setup: install, credentials, first check](00-setup.md) | Docker, Floci, Floci UI, AWS CLI, Terraform, the `floci` profile | — |
| 1 | [Your first Terraform project](01-first-project.md) | What Terraform is; the write → init → plan → apply → destroy loop; state | `labs/terraform-basics/01-first-project` |
| 2 | [Terraform syntax (HCL)](02-syntax.md) | Blocks, arguments, types, references, strings, functions, expressions | `02-syntax` |
| 3 | [File structure and the terraform block](03-file-structure.md) | How a project is split into files; `required_version`, `required_providers` | `03-file-structure` |
| 4 | [Resources and data sources](04-resource-and-data.md) | Creating vs reading; dependencies; `count`, `for_each`, `depends_on`, `lifecycle` | `04-resource-and-data` |
| 5 | [Providers](05-providers.md) | Provider configuration, endpoints, version constraints, lock file, aliases, `default_tags` | `05-providers` |
| 6 | [Passing credentials to the provider](06-credentials.md) | Where credentials come from and in which order; safety locks; assuming a role | `06-credentials` |
| 7 | [Locals and outputs](07-locals-outputs.md) | Reusing values; printing values; sensitive outputs; checks | `07-locals-outputs` |
| 8 | [The core commands](08-commands.md) | `fmt`, `validate`, `init`, `plan`, `apply`, `destroy`, `state`, `output`, `console`; drift | `08-commands` |
| 9 | [What Floci and the Floci UI cannot show (yet)](09-floci-limitations.md) | Differences from real AWS you will meet in these labs | — |

Do the chapters in order. Each builds on the one before.

## How every lab works

1. Open PowerShell **in the repository root** (the folder that contains `floci`, `labs` and `docs`).
2. Point this PowerShell window at Floci (do this once per window):

   ```powershell
   . .\floci\env.ps1
   ```

3. Go to the lab folder, then run the commands the chapter shows. For example:

   ```powershell
   cd labs\terraform-basics\01-first-project
   ```

4. Open the Floci UI page the chapter names and look at what you built.
5. **Always finish with `terraform destroy`**, then check in the UI that it is gone.

Each lab uses names that start with `tf-labNN`, so labs never clash with each other or with the course's todo-app stack.

## Symbols used in the chapters

- **UI:** where to look in the Floci UI.
- **Try it:** a small change for you to make and watch.
- **Floci note:** something that works differently from real AWS. Chapter 9 lists them all.

## Pinned versions

| Tool | Version |
|---|---|
| Floci | 2.5.0 |
| Floci UI | 0.8.0 |
| Terraform | 1.17.2 |
| Terraform AWS provider | 6.74.0 |
| AWS CLI v2 | 2.42.4 |

See [versions.md](../../../versions.md) for install commands. Use exactly these versions: newer ones may behave differently from what the chapters show.
