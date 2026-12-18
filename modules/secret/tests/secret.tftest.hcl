mock_provider "aws" {}

variables {
  name                = "dev-shop"
  primary_region      = "eu-west-1"
  dr_region           = "eu-central-1"
  primary_kms_key_arn = "arn:aws:kms:eu-west-1:111111111111:key/mrk-1"
  dr_kms_key_arn      = "arn:aws:kms:eu-central-1:111111111111:key/mrk-1"
  username            = "app_admin"
  db_name             = "app"
  password            = "test-only-value"
  password_version    = 3
}

run "secret_is_replicated_to_the_dr_region_with_its_own_key" {
  assert {
    condition     = length(aws_secretsmanager_secret.db.replica) == 1
    error_message = "The secret must have one replica."
  }

  assert {
    condition     = one(aws_secretsmanager_secret.db.replica).region == "eu-central-1"
    error_message = "The replica must be in the DR region."
  }

  assert {
    condition     = one(aws_secretsmanager_secret.db.replica).kms_key_id == "arn:aws:kms:eu-central-1:111111111111:key/mrk-1"
    error_message = "The replica must use the key of the DR region."
  }

  assert {
    condition     = aws_secretsmanager_secret.db.kms_key_id == "arn:aws:kms:eu-west-1:111111111111:key/mrk-1"
    error_message = "The secret must use the key of the primary region."
  }
}

run "value_is_write_only" {
  assert {
    condition     = aws_secretsmanager_secret_version.db.secret_string == null
    error_message = "The secret value must not be written through secret_string: that is stored in the state."
  }

  assert {
    condition     = aws_secretsmanager_secret_version.db.secret_string_wo_version == 3
    error_message = "The write-only version must follow password_version."
  }
}
