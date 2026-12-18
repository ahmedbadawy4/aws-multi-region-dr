variable "name" {
  description = "Name prefix, for example dev-shop."
  type        = string
}

variable "primary_region" {
  description = "Region of the multi-Region primary key."
  type        = string
}

variable "dr_region" {
  description = "Region of the replica key."
  type        = string
}
