variable "identifier" {
  description = "DB instance identifier of the replica."
  type        = string
}

variable "region" {
  description = "DR region, where the replica is created."
  type        = string
}

variable "vpc_id" {
  description = "VPC of the replica."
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

variable "source_db_arn" {
  description = "ARN of the primary instance."
  type        = string
}

variable "kms_key_arn" {
  description = "KMS key in the DR region that encrypts the replica and the copied backups."
  type        = string
}

variable "instance_class" {
  description = "RDS instance class. Use the class of the primary."
  type        = string
}

variable "multi_az" {
  description = "Run a standby in a second availability zone of the DR region."
  type        = bool
  default     = false
}

variable "backup_retention_period" {
  description = "Days to keep the copied automated backups."
  type        = number
}

variable "rpo_seconds" {
  description = "Recovery point objective. The lag alarm fires above this many seconds."
  type        = number
}

variable "alarm_topic_arns" {
  description = "SNS topics in the DR region that receive the alarm. Empty means the alarm only changes state."
  type        = list(string)
  default     = []
}

variable "deletion_protection" {
  description = "Block deletion of the replica."
  type        = bool
  default     = false
}
