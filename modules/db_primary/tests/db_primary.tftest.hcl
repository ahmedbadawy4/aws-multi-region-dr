mock_provider "aws" {
  mock_resource "aws_security_group" {
    defaults = {
      id = "sg-0123456789abcdef0"
    }
  }
}

variables {
  identifier              = "dev-shop-primary"
  region                  = "eu-west-1"
  vpc_id                  = "vpc-0123456789abcdef0"
  subnet_ids              = ["subnet-1", "subnet-2"]
  app_security_group_id   = "sg-0123456789abcdef0"
  kms_key_arn             = "arn:aws:kms:eu-west-1:111111111111:key/mrk-1"
  instance_class          = "db.t3.micro"
  allocated_storage       = 20
  db_name                 = "app"
  username                = "app_admin"
  password                = "test-only-value"
  password_version        = 1
  backup_retention_period = 7
}

run "database_is_encrypted_private_and_backed_up" {
  assert {
    condition     = aws_db_instance.this.storage_encrypted == true && aws_db_instance.this.kms_key_id == "arn:aws:kms:eu-west-1:111111111111:key/mrk-1"
    error_message = "The database must be encrypted with the multi-Region key."
  }

  assert {
    condition     = aws_db_instance.this.publicly_accessible == false
    error_message = "The database must not be public."
  }

  assert {
    condition     = aws_db_instance.this.backup_retention_period >= 1
    error_message = "A read replica needs automated backups on the source."
  }
}

run "password_is_not_stored_in_the_state" {
  assert {
    condition     = aws_db_instance.this.password == null
    error_message = "The password must be sent through password_wo, not password."
  }

  assert {
    condition     = aws_db_instance.this.manage_master_user_password != true
    error_message = "An RDS-managed secret exists in one region only, which defeats the DR copy."
  }

  assert {
    condition     = aws_db_instance.this.password_wo_version == 1
    error_message = "The write-only version must follow password_version."
  }
}

run "only_the_application_group_may_connect" {
  assert {
    condition     = aws_vpc_security_group_ingress_rule.from_app.referenced_security_group_id == "sg-0123456789abcdef0" && aws_vpc_security_group_ingress_rule.from_app.cidr_ipv4 == null
    error_message = "The database must accept connections from the application security group only."
  }
}

run "backups_cannot_be_switched_off" {
  command = plan

  variables {
    backup_retention_period = 0
  }

  expect_failures = [var.backup_retention_period]
}
