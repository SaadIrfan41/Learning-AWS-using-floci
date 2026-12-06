# Chapter 1: Your AWS account and the AWS CLI

## About this chapter

**Purpose:** get a brand-new AWS account ready for Terraform, safely. By the end, your AWS CLI (and Terraform) can act in your account with **your own admin user**, never with the root user, and AWS emails you before you spend money.

**What you'll be able to do by the end:**

- Explain the difference between the **root user** and an **IAM user**, and why you don't use root every day.
- Protect the account with **MFA** and a **budget alert**.
- Give the AWS CLI access in one of two ways: **`aws login`** (short-lived credentials, recommended) or an **access key** (long-lived, the classic way).
- Check which account and which user the CLI is acting as.

AWS changes its console screens often. The steps below name the pages and buttons as AWS documents them in December 2026. If a screen looks different, follow the AWS doc linked in that step.

## 1.1 Create the account

1. Go to https://aws.amazon.com and choose **Create an AWS account**.
2. Enter an email address and an account name. This email and its password become the **root user**: the one identity that can do *everything* in the account, including closing it.
3. Follow the prompts: contact details, a payment card, phone verification.
4. **Choose a plan.** Accounts created after 15 July 2025 choose between:
   - **Free account plan:** $100 of credits at sign-up, up to $100 more for completing activities. Nothing is charged to your card. It ends after **6 months or when the credits are used up**, whichever comes first, and then the account **closes** unless you upgrade (AWS keeps your data for 90 days). Some services aren't available on it.
   - **Paid account plan:** the same credits, but once they are used, your card is charged.

   For this course the free plan is the safer choice: it can't charge your card. If AWS refuses to create something because of your plan, you can upgrade later in the console; your remaining credits carry over.

> Source: [AWS Free Tier](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/free-tier.html) and [Free Tier plans](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/free-tier-plans.html).

## 1.2 Protect the root user

The root user can't be limited by any policy. If someone steals its password, they own the account. So:

1. Sign in as root at https://console.aws.amazon.com.
2. Add **MFA** (multi-factor authentication) when AWS prompts you, or from the account menu (top right) → **Security credentials** → **Multi-factor authentication (MFA)** → **Assign MFA device**. A **passkey or security key** is the strongest option; an authenticator app on your phone is fine too.
3. **Never create access keys for the root user.** AWS says it plainly: "Do NOT use your account's root credentials to create access keys."
4. After this chapter, use root only for the few tasks that need it (closing the account, changing the root email or password, some billing settings).

> Source: [Root user best practices](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_root-user.html).

## 1.3 A budget alert, before anything else

A budget doesn't stop spending, but it emails you, so a forgotten load balancer can't run for weeks.

1. In the console, open **Billing and Cost Management** → **Budgets** → **Create budget**.
2. Choose **Use a template (simplified)**.
3. Pick **Zero spend budget**: it emails you as soon as you spend anything beyond the free tier. Enter your email and create it.
4. Optional: create a second one with the **Monthly cost budget** template, for example $10, which also warns you when AWS *forecasts* you'll go over.
5. AWS sends a **verification email** to each new address: confirm it within 12 hours, or you get no alerts.

> Source: [Creating a budget](https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-create.html) and [Budget templates](https://docs.aws.amazon.com/cost-management/latest/userguide/budget-templates.html).

## 1.4 Your own admin user

For everyday work, create an **IAM user** for yourself. IAM (Identity and Access Management) users are identities *inside* your account whose permissions you choose.

> **What companies do instead:** they use **IAM Identity Center** (single sign-on) and no IAM users at all. Identity Center for AWS accounts needs **AWS Organizations**, and joining Organizations moves a free-plan account to the paid plan. For a personal course account, one IAM user with MFA is the simple, accepted choice.

1. Open the **IAM** console → **User groups** → **Create group**. Name it `admins` and attach the policy **AdministratorAccess**. (Permissions go on groups, users go in groups: easier to manage than per-user policies.)
2. **Users** → **Create user**. Name it after yourself, for example `student-admin`.
   - Tick **Provide user access to the AWS Management Console** and set a password.
   - If your console doesn't offer console access for IAM users, read the note on [Creating IAM users](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_users_create.html): AWS is changing this screen.
3. On **Set permissions**, add the user to the `admins` group.
4. Create the user. Save the **console sign-in URL** it shows (it contains your 12-digit account ID).
5. Open the new user → **Security credentials** → **Assign MFA device**, and add MFA for this user too.
6. Sign out of root. **From now on, sign in with this user**, using the sign-in URL from step 4.

`AdministratorAccess` can do almost everything. That's fine for a lab account you own. Never do this in a company account.

## 1.5 Install the AWS CLI and open a clean window

You installed the AWS CLI in Part 1 (version 2.42.4). Check it:

```powershell
aws --version
```

```
aws-cli/2.42.4 Python/3.14.10 Windows/11 exe/AMD64
```

**Use a new PowerShell window for real AWS, and never run `. .\floci\env.ps1` in it.** That script points the CLI at Floci (`AWS_ENDPOINT_URL`) with the fake `floci` profile. Keep one window for Floci and another for real AWS.

In the real-AWS window, check that nothing points at Floci:

```powershell
$env:AWS_ENDPOINT_URL
$env:AWS_PROFILE
```

Both lines must print nothing. If one prints a value, close the window and open a new one.

## 1.6 Give the CLI access: choose A or B

The CLI needs credentials to act as your user. There are two ways.

### A. `aws login` (recommended): short-lived credentials, no keys to leak

Since AWS CLI 2.32.0, you can sign the CLI in with the same user you use in the console. A browser window opens, you sign in, and the CLI receives **temporary credentials**. It refreshes them by itself for up to 12 hours, then you run `aws login` again. No secret is ever stored in a file.

1. Give your user the permission to sign in this way: in IAM, open the `admins` group → **Permissions** → **Add permissions** → **Attach policies**, and attach **SignInLocalDevelopmentAccess**. (`AdministratorAccess` usually covers it already; the named policy makes it explicit.)
2. Sign in, into a profile named `todo-aws`:

   ```powershell
   aws login --profile todo-aws
   ```

   The browser opens. Sign in as your IAM user (not root), with MFA, and choose that session. The CLI writes this to `%USERPROFILE%\.aws\config`:

   ```
   [profile todo-aws]
   login_session = arn:aws:iam::<your account ID>:user/student-admin
   region = us-east-1
   ```

   If the region is missing, add it: `aws configure set region us-east-1 --profile todo-aws`.

3. To sign out later: `aws logout --profile todo-aws`.

**If Terraform says it can't find credentials** with this profile (an older tool that doesn't understand `login_session`), add a second profile that asks the CLI for the credentials, and use that one for Terraform:

```powershell
aws configure set credential_process "aws configure export-credentials --profile todo-aws --format process" --profile todo-aws-tf
aws configure set region us-east-1 --profile todo-aws-tf
```

> Source: [Login for AWS local development](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-sign-in.html).

### B. An access key: long-lived, the classic way

An access key is an ID plus a **secret** that work until you delete them. They're stored in plain text in `%USERPROFILE%\.aws\credentials`. If they leak (a screenshot, a Git commit), anyone can use your account. AWS recommends temporary credentials (option A) instead. Use B only if A doesn't work for you.

1. In IAM, open your user → **Security credentials** → **Create access key**.
2. Choose **Command Line Interface (CLI)**, accept the warning, and create it.
3. **Download the .csv file** now: the secret is shown only once.
4. Save it in a profile:

   ```powershell
   aws configure --profile todo-aws
   ```

   ```
   AWS Access Key ID [None]: AKIA................
   AWS Secret Access Key [None]: ........................................
   Default region name [None]: us-east-1
   Default output format [None]: json
   ```

5. Delete the .csv file, never commit the key, and **delete the access key when the course ends** (IAM → your user → Security credentials → Actions → Delete).

> Source: [Authenticating with IAM user credentials](https://docs.aws.amazon.com/cli/latest/userguide/cli-authentication-user.html) and [Managing access keys](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_credentials_access-keys.html).

## 1.7 Check who you are

Tell this PowerShell window to use the profile (for the rest of the session), then ask AWS who you are:

```powershell
$env:AWS_PROFILE = "todo-aws"
aws sts get-caller-identity
```

```
{
    "UserId": "AIDA................",
    "Account": "123456789012",
    "Arn": "arn:aws:iam::123456789012:user/student-admin"
}
```

Check two things: `Account` is **your** 12-digit account ID, and the `Arn` ends with **your IAM user**, not `root`. Terraform uses the same profile, because it reads `AWS_PROFILE` too.

(If you used the `todo-aws-tf` fallback profile for Terraform, set `$env:AWS_PROFILE = "todo-aws-tf"` instead.)

## 1.8 Troubleshooting

| You see | Why | Fix |
|---|---|---|
| `aws: error: argument command: Invalid choice ... login` | CLI older than 2.32.0 | Update the AWS CLI (see versions.md), or use option B |
| `Unable to locate credentials` | No profile selected, or the login expired (12 hours) | `$env:AWS_PROFILE = "todo-aws"`, then `aws login --profile todo-aws` again |
| `get-caller-identity` shows `Account: 000000000000` | This window points at Floci | Open a new window; don't run `floci\env.ps1` in it |
| The `Arn` ends with `:root` | You logged the CLI in as the root user | `aws logout --profile todo-aws`, then sign in as your IAM user |
| `AccessDenied` on `aws login` | The user lacks the sign-in permission | Attach **SignInLocalDevelopmentAccess** (1.6 A, step 1) |
| `InvalidClientTokenId` | The access key was deleted, or mistyped | Create a new key (1.6 B) |

Next: [Chapter 2: Deploy the todo app](02-deploy-the-app.md).
