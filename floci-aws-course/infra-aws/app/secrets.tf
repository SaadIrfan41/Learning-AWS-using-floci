# Two secrets the app needs: the database password and the key that signs login tokens.
# "ephemeral" values are used during one Terraform run only: they never reach the state file or a
# plan. "value_wo" (write-only) sends them to AWS without storing them in state either.
# Terraform sends new values only when var.secrets_version changes.

ephemeral "aws_secretsmanager_random_password" "db" {
  password_length = 32
  # Letters and digits only, so the password never needs escaping.
  exclude_punctuation = true
}

ephemeral "aws_secretsmanager_random_password" "jwt" {
  password_length     = 64
  exclude_punctuation = true
}

# Stored encrypted (SecureString, AWS managed KMS key alias/aws/ssm). The backend server reads them
# at start-up with its role.
resource "aws_ssm_parameter" "db_password" {
  name             = "/${var.name}/db/password"
  description      = "Master password of the ${var.name} database"
  type             = "SecureString"
  value_wo         = ephemeral.aws_secretsmanager_random_password.db.random_password
  value_wo_version = var.secrets_version
}

resource "aws_ssm_parameter" "jwt_secret" {
  name             = "/${var.name}/backend/jwt-secret"
  description      = "Key that signs the todo app's login tokens"
  type             = "SecureString"
  value_wo         = ephemeral.aws_secretsmanager_random_password.jwt.random_password
  value_wo_version = var.secrets_version
}
