mock_provider "aws" {}

variables {
  name                 = "dev-shop"
  zone_id              = "Z0123456789ABCDEFGHIJ"
  record_name          = "shop.example.com"
  primary_alb_dns_name = "primary-123.eu-west-1.elb.amazonaws.com"
  primary_alb_zone_id  = "Z32O12XQLNTSW2"
  standby_alb_dns_name = "standby-456.eu-central-1.elb.amazonaws.com"
  standby_alb_zone_id  = "Z215JYRZR1TBD5"
}

run "primary_and_standby_records_fail_over" {
  assert {
    condition     = aws_route53_record.primary.failover_routing_policy[0].type == "PRIMARY" && aws_route53_record.standby.failover_routing_policy[0].type == "SECONDARY"
    error_message = "One record must be PRIMARY and the other SECONDARY."
  }

  assert {
    condition     = aws_route53_record.primary.name == aws_route53_record.standby.name
    error_message = "Both records must answer for the same name."
  }

  assert {
    condition     = aws_route53_record.primary.alias[0].name == "primary-123.eu-west-1.elb.amazonaws.com" && aws_route53_record.standby.alias[0].name == "standby-456.eu-central-1.elb.amazonaws.com"
    error_message = "Each record must point to the load balancer of its own region."
  }

  assert {
    condition     = aws_route53_record.primary.alias[0].evaluate_target_health == true && aws_route53_record.standby.alias[0].evaluate_target_health == true
    error_message = "Both records must evaluate target health."
  }
}

run "only_the_primary_record_has_a_health_check" {
  assert {
    condition     = aws_route53_record.primary.health_check_id == aws_route53_health_check.primary.id
    error_message = "The primary record must use the primary health check."
  }

  assert {
    condition     = aws_route53_health_check.primary.type == "HTTPS" && aws_route53_health_check.primary.resource_path == "/healthz" && aws_route53_health_check.primary.fqdn == "primary-123.eu-west-1.elb.amazonaws.com"
    error_message = "The health check must call /healthz of the primary load balancer over HTTPS."
  }

  assert {
    condition     = aws_route53_health_check.primary.invert_healthcheck != true
    error_message = "The health check must not be inverted by default: the drill inverts it by API call."
  }
}

run "interval_is_10_or_30" {
  command = plan

  variables {
    request_interval = 20
  }

  expect_failures = [var.request_interval]
}
