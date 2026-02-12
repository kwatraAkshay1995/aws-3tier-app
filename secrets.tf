# 1. Generate a random password
resource "random_password" "db_password" {
  length           = 16
  special          = true
  override_special = "_%!" # Avoid characters that might break connection strings
}

# 2. Store it in SSM Parameter Store
resource "aws_ssm_parameter" "db_password" {
  name        = "/myapp/db/password"
  description = "The database password"
  type        = "SecureString"
  value       = random_password.db_password.result

  tags = {
    environment = "dev"
  }
}
