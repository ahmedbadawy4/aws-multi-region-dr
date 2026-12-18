mock_provider "aws" {
  mock_resource "aws_kms_key" {
    defaults = {
      arn = "arn:aws:kms:eu-west-1:111111111111:key/mrk-0123456789abcdef0123456789abcdef"
    }
  }

  mock_resource "aws_kms_replica_key" {
    defaults = {
      arn = "arn:aws:kms:eu-central-1:111111111111:key/mrk-0123456789abcdef0123456789abcdef"
    }
  }
}

variables {
  name           = "dev-shop"
  primary_region = "eu-west-1"
  dr_region      = "eu-central-1"
}

run "key_is_multi_region_and_rotates" {
  assert {
    condition     = aws_kms_key.primary.multi_region == true
    error_message = "The primary key must be a multi-Region key, or it cannot have a replica."
  }

  assert {
    condition     = aws_kms_key.primary.enable_key_rotation == true
    error_message = "Key rotation must be on."
  }
}

run "replica_lives_in_the_dr_region" {
  assert {
    condition     = aws_kms_key.primary.region == "eu-west-1"
    error_message = "The primary key must be in the primary region."
  }

  assert {
    condition     = aws_kms_replica_key.dr.region == "eu-central-1"
    error_message = "The replica key must be in the DR region."
  }

  assert {
    condition     = aws_kms_replica_key.dr.primary_key_arn == aws_kms_key.primary.arn
    error_message = "The replica key must replicate the primary key."
  }
}
