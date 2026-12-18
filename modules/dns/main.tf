# The health check watches the primary load balancer. While it passes, Route 53 answers
# with the primary. When it fails, Route 53 answers with the standby.
resource "aws_route53_health_check" "primary" {
  type              = "HTTPS"
  fqdn              = var.primary_alb_dns_name
  port              = 443
  resource_path     = "/healthz"
  request_interval  = var.request_interval
  failure_threshold = var.failure_threshold
  enable_sni        = true

  tags = {
    Name = "${var.name}-primary"
  }
}

resource "aws_route53_record" "primary" {
  zone_id         = var.zone_id
  name            = var.record_name
  type            = "A"
  set_identifier  = "primary"
  health_check_id = aws_route53_health_check.primary.id

  failover_routing_policy {
    type = "PRIMARY"
  }

  alias {
    name                   = var.primary_alb_dns_name
    zone_id                = var.primary_alb_zone_id
    evaluate_target_health = true
  }
}

resource "aws_route53_record" "standby" {
  zone_id        = var.zone_id
  name           = var.record_name
  type           = "A"
  set_identifier = "standby"

  failover_routing_policy {
    type = "SECONDARY"
  }

  alias {
    name                   = var.standby_alb_dns_name
    zone_id                = var.standby_alb_zone_id
    evaluate_target_health = true
  }
}
