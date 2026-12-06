# Identities for the two EC2 servers. Code on AWS never carries access keys: each server gets
# short-lived credentials from its role through the instance metadata service.

# Trust policy: only the EC2 service may give these roles to an instance.
data "aws_iam_policy_document" "ec2_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "server" {
  for_each = toset(["backend", "frontend"])

  name               = "${var.name}-${each.key}-server"
  assume_role_policy = data.aws_iam_policy_document.ec2_trust.json
}

# Both servers: pull images from ECR, and accept Session Manager connections (no SSH needed).
locals {
  server_managed_policies = {
    ecr = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
    ssm = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
  }

  server_policy_pairs = {
    for pair in setproduct(keys(aws_iam_role.server), keys(local.server_managed_policies)) :
    "${pair[0]}-${pair[1]}" => { role = pair[0], policy = local.server_managed_policies[pair[1]] }
  }
}

resource "aws_iam_role_policy_attachment" "server" {
  for_each = local.server_policy_pairs

  role       = aws_iam_role.server[each.value.role].name
  policy_arn = each.value.policy
}

# The backend only: its two secrets in Parameter Store, and the files in the attachments bucket.
data "aws_iam_policy_document" "backend" {
  statement {
    sid       = "ReadAppSecrets"
    actions   = ["ssm:GetParameter"]
    resources = [aws_ssm_parameter.db_password.arn, aws_ssm_parameter.jwt_secret.arn]
  }

  statement {
    sid       = "ListAttachmentsBucket"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.attachments.arn]
  }

  statement {
    sid       = "ReadWriteAttachments"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.attachments.arn}/*"]
  }
}

resource "aws_iam_role_policy" "backend" {
  name   = "${var.name}-backend-app"
  role   = aws_iam_role.server["backend"].id
  policy = data.aws_iam_policy_document.backend.json
}

# An instance profile is the "holder" that puts a role on an EC2 instance.
resource "aws_iam_instance_profile" "server" {
  for_each = aws_iam_role.server

  name = each.value.name
  role = each.value.name
}
