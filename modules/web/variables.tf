variable "name" {
  description = "Name prefix, for example dev-shop-primary. The load balancer name is its first 32 characters."
  type        = string
}

variable "region" {
  description = "Region of this web tier."
  type        = string
}

variable "role" {
  description = "primary or standby. It is a tag and part of the instance names."
  type        = string

  validation {
    condition     = contains(["primary", "standby"], var.role)
    error_message = "role must be primary or standby."
  }
}

variable "vpc_id" {
  description = "VPC of the web tier."
  type        = string
}

variable "public_subnet_ids" {
  description = "Public subnets for the load balancer."
  type        = list(string)
}

variable "private_subnet_ids" {
  description = "Private subnets for the instances."
  type        = list(string)
}

variable "alb_security_group_id" {
  description = "Security group of the load balancer."
  type        = string
}

variable "app_security_group_id" {
  description = "Security group of the instances."
  type        = string
}

variable "certificate_arn" {
  description = "ACM certificate in this region for the application's host name."
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type. It must be x86_64."
  type        = string
}

variable "min_size" {
  description = "Smallest number of instances. The standby needs at least 1, so it is warm."
  type        = number
}

variable "desired_capacity" {
  description = "Starting number of instances. Terraform ignores later changes, the failover drill sets it."
  type        = number
}

variable "max_size" {
  description = "Largest number of instances. It must allow the standby to grow to the primary size."
  type        = number
}

variable "app_port" {
  description = "Port the instances listen on."
  type        = number
  default     = 8080
}

variable "db_host" {
  description = "Host name of the database in this region. In the standby region it is the replica."
  type        = string
}

variable "db_port" {
  description = "Port of the database."
  type        = number
}

variable "secret_name" {
  description = "Name of the database secret. The same name exists in both regions."
  type        = string
}

variable "kms_key_arn" {
  description = "KMS key of this region that encrypts the secret."
  type        = string
}

variable "deletion_protection" {
  description = "Block deletion of the load balancer."
  type        = bool
  default     = false
}
