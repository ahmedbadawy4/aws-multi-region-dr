variable "name" {
  description = "Name prefix for the health check tag."
  type        = string
}

variable "zone_id" {
  description = "ID of an existing public Route 53 hosted zone."
  type        = string
}

variable "record_name" {
  description = "Host name of the application, for example app.example.com. It must be inside the hosted zone."
  type        = string
}

variable "primary_alb_dns_name" {
  description = "DNS name of the primary load balancer."
  type        = string
}

variable "primary_alb_zone_id" {
  description = "Route 53 zone ID of the primary load balancer."
  type        = string
}

variable "standby_alb_dns_name" {
  description = "DNS name of the standby load balancer."
  type        = string
}

variable "standby_alb_zone_id" {
  description = "Route 53 zone ID of the standby load balancer."
  type        = string
}

variable "request_interval" {
  description = "Seconds between health checks: 10 or 30. 10 costs more."
  type        = number
  default     = 30

  validation {
    condition     = contains([10, 30], var.request_interval)
    error_message = "request_interval must be 10 or 30."
  }
}

variable "failure_threshold" {
  description = "Consecutive failed checks before the primary counts as down."
  type        = number
  default     = 3
}
