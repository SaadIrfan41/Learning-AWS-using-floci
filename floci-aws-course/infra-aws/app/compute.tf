# Two EC2 servers, one per tier. Each starts Docker and runs one container of the app,
# pulled from our ECR repositories.

# The newest Amazon Linux 2023 image (x86_64), from AWS's public parameter: never a hard-coded AMI ID.
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

locals {
  registry = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${data.aws_region.current.region}.amazonaws.com"
}

resource "aws_instance" "backend" {
  ami                    = data.aws_ssm_parameter.al2023.insecure_value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.this["public-a"].id
  vpc_security_group_ids = [aws_security_group.backend.id]
  iam_instance_profile   = aws_iam_instance_profile.server["backend"].name

  # IMDSv2 only. Hop limit 2, so the container (one network hop further) can get the role's credentials.
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  user_data = templatefile("${path.module}/templates/backend.sh.tftpl", {
    region             = data.aws_region.current.region
    registry           = local.registry
    image              = "${aws_ecr_repository.app["backend"].repository_url}:${var.app_version}"
    db_host            = aws_db_instance.main.address
    db_name            = aws_db_instance.main.db_name
    db_user            = aws_db_instance.main.username
    db_password_param  = aws_ssm_parameter.db_password.name
    jwt_secret_param   = aws_ssm_parameter.jwt_secret.name
    attachments_bucket = aws_s3_bucket.attachments.bucket
  })
  # A changed start-up script means a new server, not a reboot of the old one.
  user_data_replace_on_change = true

  root_block_device {
    volume_type = "gp3"
    encrypted   = true
  }

  tags = { Name = "${var.name}-backend" }
}

resource "aws_instance" "frontend" {
  ami                    = data.aws_ssm_parameter.al2023.insecure_value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.this["public-b"].id
  vpc_security_group_ids = [aws_security_group.frontend.id]
  iam_instance_profile   = aws_iam_instance_profile.server["frontend"].name

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  user_data = templatefile("${path.module}/templates/frontend.sh.tftpl", {
    region   = data.aws_region.current.region
    registry = local.registry
    image    = "${aws_ecr_repository.app["frontend"].repository_url}:${var.app_version}"
  })
  user_data_replace_on_change = true

  root_block_device {
    volume_type = "gp3"
    encrypted   = true
  }

  tags = { Name = "${var.name}-frontend" }
}
