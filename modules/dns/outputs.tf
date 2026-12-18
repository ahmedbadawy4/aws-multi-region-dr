output "health_check_id" {
  description = "ID of the primary health check. The drill inverts it to force traffic to the standby."
  value       = aws_route53_health_check.primary.id
}

output "fqdn" {
  description = "Host name of the application."
  value       = aws_route53_record.primary.fqdn
}
