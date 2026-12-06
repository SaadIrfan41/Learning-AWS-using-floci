# The database: PostgreSQL on Amazon RDS, in the two private db subnets.

# RDS needs subnets in at least two Availability Zones, even for a single database.
resource "aws_db_subnet_group" "main" {
  name       = "${var.name}-db"
  subnet_ids = local.db_subnet_ids
}

resource "aws_db_instance" "main" {
  identifier     = "${var.name}-db"
  engine         = "postgres"
  engine_version = "17" # major version only: RDS picks the newest 17.x and keeps it patched
  instance_class = var.db_instance_class

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true

  db_name  = var.name
  username = var.name
  # The same random password as /todo/db/password, sent write-only (never in the state).
  password_wo         = ephemeral.aws_secretsmanager_random_password.db.random_password
  password_wo_version = var.secrets_version

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.db.id]
  publicly_accessible    = false
  multi_az               = false # one copy; production would use true (a standby in the other AZ)

  auto_minor_version_upgrade = true

  # LAB SETTINGS. Production keeps backups and a final snapshot, and turns deletion protection on.
  backup_retention_period = 0
  skip_final_snapshot     = true
  deletion_protection     = false
  apply_immediately       = true
}
