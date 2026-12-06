# Our own private image registry: one ECR repository per app image.
# The images come from GHCR; you copy them here with docker pull / tag / push.

resource "aws_ecr_repository" "app" {
  for_each = toset(["backend", "frontend"])

  name = "${var.name}-${each.key}"

  # A tag can never point at a different image once pushed: 1.0.0 always means the same thing.
  image_tag_mutability = "IMMUTABLE"

  # Lab only: lets `terraform destroy` delete the repository even when images are still in it.
  force_delete = true

  image_scanning_configuration {
    scan_on_push = true
  }
}

# Keep the 5 newest images per repository; older ones are deleted automatically.
resource "aws_ecr_lifecycle_policy" "app" {
  for_each   = aws_ecr_repository.app
  repository = each.value.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep the 5 newest images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 5
      }
      action = { type = "expire" }
    }]
  })
}
