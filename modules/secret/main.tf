# The credentials live in Secrets Manager and are copied to the DR region by Secrets
# Manager itself. If the primary region is down, the application in the DR region still
# reads its own copy. The value is written with a write-only argument, so it is not
# stored in the Terraform state.
resource "aws_secretsmanager_secret" "db" {
  region = var.primary_region

  name                    = "${var.name}/db-credentials"
  description             = "Database credentials of ${var.name}, replicated to ${var.dr_region}"
  kms_key_id              = var.primary_kms_key_arn
  recovery_window_in_days = var.recovery_window_in_days

  replica {
    region     = var.dr_region
    kms_key_id = var.dr_kms_key_arn
  }
}

resource "aws_secretsmanager_secret_version" "db" {
  region = var.primary_region

  secret_id = aws_secretsmanager_secret.db.id
  secret_string_wo = jsonencode({
    username = var.username
    password = var.password
    dbname   = var.db_name
  })
  secret_string_wo_version = var.password_version
}
