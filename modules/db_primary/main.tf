resource "aws_db_subnet_group" "this" {
  region = var.region

  name       = var.identifier
  subnet_ids = var.subnet_ids

  tags = {
    Name = var.identifier
  }
}

resource "aws_security_group" "db" {
  region = var.region

  name        = "${var.identifier}-db"
  description = "Database: PostgreSQL from the application instances only"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.identifier}-db"
  }
}

resource "aws_vpc_security_group_ingress_rule" "from_app" {
  region = var.region

  security_group_id            = aws_security_group.db.id
  description                  = "PostgreSQL from the application instances"
  referenced_security_group_id = var.app_security_group_id
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
}

resource "aws_db_instance" "this" {
  region = var.region

  identifier     = var.identifier
  engine         = "postgres"
  engine_version = var.engine_version
  instance_class = var.instance_class
  multi_az       = var.multi_az

  allocated_storage = var.allocated_storage
  storage_type      = "gp3"
  storage_encrypted = true
  kms_key_id        = var.kms_key_arn

  db_name  = var.db_name
  username = var.username

  # The password is write-only: it is sent to RDS and never stored in the Terraform state.
  # It is the same value that the secret module writes to Secrets Manager.
  password_wo         = var.password
  password_wo_version = var.password_version

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.db.id]
  publicly_accessible    = false

  # A read replica needs automated backups on the source.
  backup_retention_period             = var.backup_retention_period
  copy_tags_to_snapshot               = true
  iam_database_authentication_enabled = true
  enabled_cloudwatch_logs_exports     = ["postgresql", "upgrade"]

  deletion_protection       = var.deletion_protection
  skip_final_snapshot       = var.skip_final_snapshot
  final_snapshot_identifier = var.skip_final_snapshot ? null : "${var.identifier}-final"

  tags = {
    Name = var.identifier
    Role = "primary"
  }
}
