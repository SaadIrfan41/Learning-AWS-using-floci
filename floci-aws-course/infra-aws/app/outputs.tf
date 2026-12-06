output "app_url" {
  description = "Open this in your browser"
  value       = "http://${aws_lb.main.dns_name}"
}

output "ecr_repository_urls" {
  description = "Where to push the app's images"
  value       = { for key, repo in aws_ecr_repository.app : repo.name => repo.repository_url }
}

output "instance_ids" {
  description = "The two servers (connect with Session Manager)"
  value       = { backend = aws_instance.backend.id, frontend = aws_instance.frontend.id }
}

output "db_address" {
  description = "The database's private DNS name (reachable only from the backend)"
  value       = aws_db_instance.main.address
}

output "attachments_bucket" {
  value = aws_s3_bucket.attachments.bucket
}
