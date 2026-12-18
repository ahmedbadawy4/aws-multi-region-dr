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
  description = "Database replica: PostgreSQL from the application instances only"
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

# Cross-Region read replica. It is encrypted with the replica key of the DR region.
# The instance class matches the primary: after a promotion the replica takes the
# whole write load.
resource "aws_db_instance" "this" {
  region = var.region

  identifier          = var.identifier
  replicate_source_db = var.source_db_arn
  instance_class      = var.instance_class
  multi_az            = var.multi_az

  storage_type      = "gp3"
  storage_encrypted = true
  kms_key_id        = var.kms_key_arn

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.db.id]
  publicly_accessible    = false

  copy_tags_to_snapshot           = true
  enabled_cloudwatch_logs_exports = ["postgresql", "upgrade"]

  deletion_protection = var.deletion_protection
  skip_final_snapshot = true

  tags = {
    Name = var.identifier
    Role = "replica"
  }
}

# A second recovery path that does not depend on the replica: the automated backups of
# the primary are copied to the DR region, so a point-in-time restore is possible there.
resource "aws_db_instance_automated_backups_replication" "this" {
  region = var.region

  source_db_instance_arn = var.source_db_arn
  kms_key_id             = var.kms_key_arn
  retention_period       = var.backup_retention_period
}

# Replica lag is the data you would lose in a failover. No data counts as a breach:
# a broken replica reports nothing.
resource "aws_cloudwatch_metric_alarm" "replica_lag" {
  region = var.region

  alarm_name          = "${var.identifier}-replica-lag"
  alarm_description   = "Replica lag is above the RPO of ${var.rpo_seconds} seconds, or the replica reports nothing"
  namespace           = "AWS/RDS"
  metric_name         = "ReplicaLag"
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 5
  threshold           = var.rpo_seconds
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "breaching"
  alarm_actions       = var.alarm_topic_arns
  ok_actions          = var.alarm_topic_arns

  dimensions = {
    DBInstanceIdentifier = aws_db_instance.this.identifier
  }
}
