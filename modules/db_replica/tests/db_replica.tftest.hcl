mock_provider "aws" {
  mock_resource "aws_security_group" {
    defaults = {
      id = "sg-0123456789abcdef0"
    }
  }
}

variables {
  identifier              = "dev-shop-dr"
  region                  = "eu-central-1"
  vpc_id                  = "vpc-0123456789abcdef0"
  subnet_ids              = ["subnet-1", "subnet-2"]
  app_security_group_id   = "sg-0123456789abcdef0"
  source_db_arn           = "arn:aws:rds:eu-west-1:111111111111:db:dev-shop-primary"
  kms_key_arn             = "arn:aws:kms:eu-central-1:111111111111:key/mrk-1"
  instance_class          = "db.t3.micro"
  backup_retention_period = 7
  rpo_seconds             = 300
}

run "replica_follows_the_primary_and_uses_the_dr_key" {
  assert {
    condition     = aws_db_instance.this.replicate_source_db == "arn:aws:rds:eu-west-1:111111111111:db:dev-shop-primary"
    error_message = "A cross-Region replica must name its source by ARN."
  }

  assert {
    condition     = aws_db_instance.this.kms_key_id == "arn:aws:kms:eu-central-1:111111111111:key/mrk-1"
    error_message = "A cross-Region replica must be encrypted with a key of the DR region."
  }

  assert {
    condition     = aws_db_instance.this.region == "eu-central-1" && aws_db_instance.this.publicly_accessible == false
    error_message = "The replica must be private and in the DR region."
  }

  assert {
    condition     = aws_db_instance.this.instance_class == "db.t3.micro"
    error_message = "The replica must have the instance class of the primary."
  }
}

run "backups_are_copied_to_the_dr_region" {
  assert {
    condition     = aws_db_instance_automated_backups_replication.this.source_db_instance_arn == "arn:aws:rds:eu-west-1:111111111111:db:dev-shop-primary"
    error_message = "The backups of the primary must be copied."
  }

  assert {
    condition     = aws_db_instance_automated_backups_replication.this.kms_key_id == "arn:aws:kms:eu-central-1:111111111111:key/mrk-1" && aws_db_instance_automated_backups_replication.this.region == "eu-central-1"
    error_message = "The copied backups must be encrypted in the DR region."
  }
}

run "lag_alarm_follows_the_rpo" {
  assert {
    condition     = aws_cloudwatch_metric_alarm.replica_lag.metric_name == "ReplicaLag" && aws_cloudwatch_metric_alarm.replica_lag.threshold == 300
    error_message = "The alarm must watch ReplicaLag with the RPO as threshold."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.replica_lag.treat_missing_data == "breaching"
    error_message = "A replica that reports nothing must raise the alarm."
  }
}
