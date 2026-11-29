# Role ARNs the ECS task definitions need (chapters 17-19).

output "task_execution_role_arn" {
  description = "ARN of the ECS task execution role (executionRoleArn in task definitions)"
  value       = aws_iam_role.task_execution.arn
}

output "backend_task_role_arn" {
  description = "ARN of the backend task role (taskRoleArn in the backend task definition)"
  value       = aws_iam_role.backend_task.arn
}

# Security group IDs, keyed by tier, for the ECS services and the ALB (chapters 17-19).
output "security_group_ids" {
  description = "Security group IDs: alb, frontend, backend, db, efs"
  value = {
    alb      = aws_security_group.alb.id
    frontend = aws_security_group.frontend.id
    backend  = aws_security_group.backend.id
    db       = aws_security_group.db.id
    efs      = aws_security_group.efs.id
  }
}
