mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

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

  mock_resource "aws_db_instance" {
    defaults = {
      arn = "arn:aws:rds:eu-west-1:111111111111:db:mock"
    }
  }

  mock_resource "aws_lb" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:eu-west-1:111111111111:loadbalancer/app/mock/0123456789abcdef"
    }
  }

  mock_resource "aws_lb_target_group" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:eu-west-1:111111111111:targetgroup/mock/0123456789abcdef"
    }
  }

  mock_data "aws_availability_zones" {
    defaults = {
      names = ["eu-west-1a", "eu-west-1b", "eu-west-1c"]
    }
  }

  mock_resource "aws_launch_template" {
    defaults = {
      id = "lt-0123456789abcdef0"
    }
  }

  mock_resource "aws_vpc" {
    defaults = {
      id = "vpc-0123456789abcdef0"
    }
  }

  mock_resource "aws_subnet" {
    defaults = {
      id = "subnet-0123456789abcdef0"
    }
  }

  mock_resource "aws_security_group" {
    defaults = {
      id = "sg-0123456789abcdef0"
    }
  }

  mock_resource "aws_route_table" {
    defaults = {
      id = "rtb-0123456789abcdef0"
    }
  }

  mock_resource "aws_internet_gateway" {
    defaults = {
      id = "igw-0123456789abcdef0"
    }
  }
}

variables {
  application             = "shop"
  environment             = "dev"
  zone_id                 = "Z0123456789ABCDEFGHIJ"
  record_name             = "shop.example.com"
  primary_certificate_arn = "arn:aws:acm:eu-west-1:111111111111:certificate/00000000-0000-0000-0000-000000000000"
  dr_certificate_arn      = "arn:aws:acm:eu-central-1:111111111111:certificate/00000000-0000-0000-0000-000000000000"
  db_password             = "test-only-value"
}

run "defaults_build_and_feed_the_drill" {
  assert {
    condition     = output.drill_config.primary_region == "eu-west-1" && output.drill_config.dr_region == "eu-central-1"
    error_message = "The drill must get both regions."
  }

  assert {
    condition     = output.drill_config.rpo_seconds == 300 && output.drill_config.target_capacity == 2
    error_message = "The drill must get the RPO and the capacity to restore."
  }

  assert {
    condition     = module.kms.primary_key_arn != module.kms.dr_key_arn
    error_message = "Each region needs its own key ARN."
  }
}

run "regions_must_differ" {
  command = plan

  variables {
    dr_region = "eu-west-1"
  }

  expect_failures = [var.dr_region]
}

run "ranges_must_not_overlap" {
  command = plan

  variables {
    dr_vpc_cidr = "10.10.5.0/24"
  }

  expect_failures = [var.dr_vpc_cidr]
}

run "standby_must_be_warm" {
  command = plan

  variables {
    standby_capacity = 0
  }

  expect_failures = [var.standby_capacity]
}

run "names_follow_the_naming_rules" {
  command = plan

  variables {
    application = "Shop_App"
  }

  expect_failures = [var.application]
}
