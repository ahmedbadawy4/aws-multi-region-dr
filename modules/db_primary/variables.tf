variable "identifier" {
  description = "DB instance identifier."
  type        = string
}

variable "region" {
  description = "Region of the database."
  type        = string
}

variable "vpc_id" {
  description = "VPC of the database."
  type        = string
}

variable "subnet_ids" {
  description = "Private subnets for the DB subnet group. At least two availability zones."
  type        = list(string)
}

variable "app_security_group_id" {
  description = "Security group of the application instances. It is the only source allowed to connect."
  type        = string
}

variable "kms_key_arn" {
  description = "KMS key that encrypts the storage. Use the multi-Region primary key."
  type        = string
}

variable "engine_version" {
  description = "PostgreSQL version. A major version such as 17 lets RDS pick the current minor version."
  type        = string
  default     = "17"
}

variable "instance_class" {
  description = "RDS instance class."
  type        = string
}

variable "allocated_storage" {
  description = "Storage in GiB."
  type        = number
}

variable "multi_az" {
  description = "Run a standby in a second availability zone of the same region."
  type        = bool
  default     = false
}

variable "db_name" {
  description = "Name of the first database."
  type        = string
}

variable "username" {
  description = "Master user name."
  type        = string
}

variable "password" {
  description = "Master password. Ephemeral: Terraform sends it to RDS and does not store it."
  type        = string
  sensitive   = true
  ephemeral   = true
  default     = null
}

variable "password_version" {
  description = "Change this number to send the password to RDS again."
  type        = number
}

variable "backup_retention_period" {
  description = "Days to keep automated backups. Must be at least 1 because the read replica needs them."
  type        = number

  validation {
    condition     = var.backup_retention_period >= 1 && var.backup_retention_period <= 35
    error_message = "backup_retention_period must be between 1 and 35."
  }
}

variable "deletion_protection" {
  description = "Block deletion of the instance."
  type        = bool
  default     = false
}

variable "skip_final_snapshot" {
  description = "Skip the snapshot that RDS takes when the instance is deleted."
  type        = bool
  default     = true
}
