variable "name" {
  description = "Name prefix for the resources, for example dev-shop-primary."
  type        = string
}

variable "region" {
  description = "Region of the VPC."
  type        = string
}

variable "cidr" {
  description = "IPv4 range of the VPC. Use a different range in each region so the two networks can be connected later."
  type        = string
}

variable "app_port" {
  description = "Port the application instances listen on."
  type        = number
  default     = 8080
}
