output "application_url" {
  description = "URL of the application."
  value       = "https://${module.dns.fqdn}"
}

output "primary_alb_dns_name" {
  description = "DNS name of the primary load balancer."
  value       = module.web_primary.alb_dns_name
}

output "standby_alb_dns_name" {
  description = "DNS name of the standby load balancer."
  value       = module.web_standby.alb_dns_name
}

output "drill_config" {
  description = "Everything the failover drill needs. Save it with: terraform output -json drill_config > drill.json"
  value = {
    primary_region     = var.primary_region
    dr_region          = var.dr_region
    dr_db_identifier   = module.db_replica.identifier
    dr_asg_name        = module.web_standby.asg_name
    health_check_id    = module.dns.health_check_id
    rpo_seconds        = var.rpo_seconds
    target_capacity    = var.primary_capacity
    backup_retention   = var.backup_retention_days
    application_health = "https://${module.dns.fqdn}/healthz"
  }
}
