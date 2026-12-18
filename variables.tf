variable "application" {
  description = "Application name. Lowercase letters, digits and single hyphens, up to 21 characters. It is part of every resource name."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9]*(-[a-z0-9]+)*$", var.application)) && length(var.application) <= 21
    error_message = "application must use lowercase letters, digits and single hyphens, start with a letter and be at most 21 characters."
  }
}

variable "environment" {
  description = "Environment name such as dev or prod. Same rules as application, up to 8 characters."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9]*(-[a-z0-9]+)*$", var.environment)) && length(var.environment) <= 8
    error_message = "environment must use lowercase letters, digits and single hyphens, start with a letter and be at most 8 characters."
  }
}

variable "primary_region" {
  description = "Region that serves traffic in normal operation."
  type        = string
  default     = "eu-west-1"
}

variable "dr_region" {
  description = "Region that takes over. It must differ from primary_region."
  type        = string
  default     = "eu-central-1"

  validation {
    condition     = var.dr_region != var.primary_region
    error_message = "dr_region must differ from primary_region."
  }
}

variable "primary_vpc_cidr" {
  description = "IPv4 range of the primary VPC."
  type        = string
  default     = "10.10.0.0/16"
}

variable "dr_vpc_cidr" {
  description = "IPv4 range of the DR VPC. It must not overlap the primary range."
  type        = string
  default     = "10.20.0.0/16"

  validation {
    condition     = sum([for i, o in split(".", cidrhost(var.dr_vpc_cidr, 0)) : tonumber(o) * pow(256, 3 - i)]) + pow(2, 32 - tonumber(split("/", var.dr_vpc_cidr)[1])) <= sum([for i, o in split(".", cidrhost(var.primary_vpc_cidr, 0)) : tonumber(o) * pow(256, 3 - i)]) || sum([for i, o in split(".", cidrhost(var.primary_vpc_cidr, 0)) : tonumber(o) * pow(256, 3 - i)]) + pow(2, 32 - tonumber(split("/", var.primary_vpc_cidr)[1])) <= sum([for i, o in split(".", cidrhost(var.dr_vpc_cidr, 0)) : tonumber(o) * pow(256, 3 - i)])
    error_message = "dr_vpc_cidr must not overlap primary_vpc_cidr."
  }
}

variable "zone_id" {
  description = "ID of an existing public Route 53 hosted zone."
  type        = string
}

variable "record_name" {
  description = "Host name of the application, for example app.example.com. It must be inside the hosted zone."
  type        = string
}

variable "primary_certificate_arn" {
  description = "ACM certificate for record_name in the primary region."
  type        = string
}

variable "dr_certificate_arn" {
  description = "ACM certificate for record_name in the DR region. ACM certificates are regional, so the DR region needs its own."
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type of the web servers. It must be x86_64."
  type        = string
  default     = "t3.micro"
}

variable "primary_capacity" {
  description = "Number of web servers in the primary region."
  type        = number
  default     = 2
}

variable "standby_capacity" {
  description = "Number of web servers kept running in the DR region. At least 1, so the standby is warm."
  type        = number
  default     = 1

  validation {
    condition     = var.standby_capacity >= 1
    error_message = "standby_capacity must be at least 1."
  }
}

variable "db_instance_class" {
  description = "RDS instance class. The replica uses the same class."
  type        = string
  default     = "db.t3.micro"
}

variable "db_allocated_storage" {
  description = "Database storage in GiB."
  type        = number
  default     = 20
}

variable "db_name" {
  description = "Name of the first database."
  type        = string
  default     = "app"
}

variable "db_username" {
  description = "Master user name."
  type        = string
  default     = "app_admin"
}

variable "db_password" {
  description = "Master password. Needed on the first apply and whenever you change db_password_version. Ephemeral: Terraform sends it to RDS and Secrets Manager and does not store it. See the README for how to generate it."
  type        = string
  sensitive   = true
  ephemeral   = true
  default     = null
}

variable "db_password_version" {
  description = "Increase this number to write db_password to RDS and Secrets Manager again."
  type        = number
  default     = 1
}

variable "db_multi_az" {
  description = "Run a standby of the primary database in a second availability zone of the primary region. Costs about twice as much."
  type        = bool
  default     = false
}

variable "backup_retention_days" {
  description = "Days to keep the automated backups, in both regions."
  type        = number
  default     = 7
}

variable "rpo_seconds" {
  description = "Recovery point objective: the most replica lag you accept, in seconds. The lag alarm and the failover drill use it."
  type        = number
  default     = 300
}

variable "health_check_interval" {
  description = "Seconds between Route 53 health checks of the primary: 10 or 30. 10 costs more."
  type        = number
  default     = 30
}

variable "health_check_failures" {
  description = "Consecutive failed health checks before Route 53 answers with the standby."
  type        = number
  default     = 3
}

variable "alarm_topic_arns" {
  description = "SNS topics in the DR region that receive the replica lag alarm. Empty means the alarm only changes state."
  type        = list(string)
  default     = []
}

variable "deletion_protection" {
  description = "Block deletion of the databases and load balancers. Set it to true for anything real."
  type        = bool
  default     = false
}
