# The private bucket where the backend keeps users' attachments.
# Bucket names are global across all AWS accounts, so the account ID makes ours unique.

resource "aws_s3_bucket" "attachments" {
  bucket = "${var.name}-attachments-${data.aws_caller_identity.current.account_id}"

  # Lab only: lets `terraform destroy` delete the bucket even when files are still in it.
  force_destroy = true
}

resource "aws_s3_bucket_versioning" "attachments" {
  bucket = aws_s3_bucket.attachments.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "attachments" {
  bucket = aws_s3_bucket.attachments.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Objects always belong to the bucket owner; ACLs are switched off.
resource "aws_s3_bucket_ownership_controls" "attachments" {
  bucket = aws_s3_bucket.attachments.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "attachments" {
  bucket                  = aws_s3_bucket.attachments.id
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}
