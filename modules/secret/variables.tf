variable "name" {
  description = "Name prefix, for example dev-shop. The secret is named <name>/db-credentials."
  type        = string
}

variable "primary_region" {
  description = "Region where the secret is created."
  type        = string
}

variable "dr_region" {
  description = "Region the secret is replicated to."
  type        = string
}

variable "primary_kms_key_arn" {
  description = "KMS key that encrypts the secret in the primary region."
  type        = string
}

variable "dr_kms_key_arn" {
  description = "KMS key that encrypts the secret copy in the DR region."
  type        = string
}

variable "username" {
  description = "Database user name stored in the secret."
  type        = string
}

variable "db_name" {
  description = "Database name stored in the secret."
  type        = string
}

variable "password" {
  description = "Database password. Ephemeral: Terraform does not store it."
  type        = string
  sensitive   = true
  ephemeral   = true
  default     = null
}

variable "password_version" {
  description = "Change this number to write the password again."
  type        = number
}

variable "recovery_window_in_days" {
  description = "Days Secrets Manager keeps a deleted secret before removing it."
  type        = number
  default     = 7
}
