mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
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

  mock_resource "aws_launch_template" {
    defaults = {
      id = "lt-0123456789abcdef0"
    }
  }
}

variables {
  name                  = "dev-shop-dr"
  region                = "eu-central-1"
  role                  = "standby"
  vpc_id                = "vpc-0123456789abcdef0"
  public_subnet_ids     = ["subnet-1", "subnet-2"]
  private_subnet_ids    = ["subnet-3", "subnet-4"]
  alb_security_group_id = "sg-0000000000000000a"
  app_security_group_id = "sg-0000000000000000b"
  certificate_arn       = "arn:aws:acm:eu-central-1:111111111111:certificate/00000000-0000-0000-0000-000000000000"
  instance_type         = "t3.micro"
  min_size              = 1
  desired_capacity      = 1
  max_size              = 4
  db_host               = "dev-shop-dr.abcdefghij.eu-central-1.rds.amazonaws.com"
  db_port               = 5432
  secret_name           = "dev-shop/db-credentials"
  kms_key_arn           = "arn:aws:kms:eu-central-1:111111111111:key/mrk-1"
}

run "load_balancer_serves_https_and_redirects_http" {
  assert {
    condition     = aws_lb_listener.https.port == 443 && aws_lb_listener.https.protocol == "HTTPS" && strcontains(aws_lb_listener.https.ssl_policy, "TLS13")
    error_message = "The HTTPS listener must use a TLS 1.3 policy."
  }

  assert {
    condition     = aws_lb_listener.http_redirect.default_action[0].type == "redirect" && aws_lb_listener.http_redirect.default_action[0].redirect[0].protocol == "HTTPS"
    error_message = "Plain HTTP must redirect to HTTPS."
  }

  assert {
    condition     = aws_lb.this.internal == false && aws_lb.this.drop_invalid_header_fields == true
    error_message = "The load balancer is public and must drop invalid headers."
  }
}

run "instances_are_hardened_and_private" {
  assert {
    condition     = aws_launch_template.this.metadata_options[0].http_tokens == "required"
    error_message = "IMDSv2 must be required."
  }

  assert {
    condition     = tostring(aws_launch_template.this.block_device_mappings[0].ebs[0].encrypted) == "true"
    error_message = "The root volume must be encrypted."
  }

  assert {
    condition     = aws_autoscaling_group.this.health_check_type == "ELB"
    error_message = "The group must replace instances that fail the load balancer check."
  }
}

run "standby_is_warm" {
  assert {
    condition     = aws_autoscaling_group.this.min_size >= 1 && aws_autoscaling_group.this.max_size >= aws_autoscaling_group.this.desired_capacity
    error_message = "The standby needs at least one running instance and room to grow."
  }
}

run "role_is_primary_or_standby" {
  command = plan

  variables {
    role = "spare"
  }

  expect_failures = [var.role]
}
