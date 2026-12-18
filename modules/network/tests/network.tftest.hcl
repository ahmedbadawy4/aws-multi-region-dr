mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = {
      names = ["eu-west-1a", "eu-west-1b", "eu-west-1c"]
    }
  }

  mock_resource "aws_launch_template" {
    defaults = {
      id = "lt-0123456789abcdef0"
    }
  }

  mock_resource "aws_vpc" {
    defaults = {
      id = "vpc-0123456789abcdef0"
    }
  }

  mock_resource "aws_subnet" {
    defaults = {
      id = "subnet-0123456789abcdef0"
    }
  }

  mock_resource "aws_security_group" {
    defaults = {
      id = "sg-0123456789abcdef0"
    }
  }

  mock_resource "aws_route_table" {
    defaults = {
      id = "rtb-0123456789abcdef0"
    }
  }

  mock_resource "aws_internet_gateway" {
    defaults = {
      id = "igw-0123456789abcdef0"
    }
  }
}

variables {
  name   = "dev-shop-primary"
  region = "eu-west-1"
  cidr   = "10.10.0.0/16"
}

run "two_availability_zones_of_each_subnet_kind" {
  assert {
    condition     = length(aws_subnet.public) == 2 && length(aws_subnet.private) == 2
    error_message = "Expected two public and two private subnets."
  }

  assert {
    condition     = aws_subnet.private[0].availability_zone != aws_subnet.private[1].availability_zone
    error_message = "The private subnets must be in different availability zones."
  }

  assert {
    condition     = aws_subnet.public[0].cidr_block == "10.10.0.0/24" && aws_subnet.private[0].cidr_block == "10.10.10.0/24"
    error_message = "The subnets must be carved from the VPC range."
  }
}

run "only_the_public_route_table_reaches_the_internet" {
  assert {
    condition     = aws_route.public_internet.route_table_id == aws_route_table.public.id
    error_message = "The internet route must be on the public route table."
  }

  assert {
    condition     = aws_route_table_association.private[0].route_table_id == aws_route_table.private.id
    error_message = "The private subnets must use the private route table, which has no internet route."
  }
}

run "application_accepts_the_load_balancer_only" {
  assert {
    condition     = aws_vpc_security_group_ingress_rule.app_from_alb.referenced_security_group_id == aws_security_group.alb.id
    error_message = "The application group must accept traffic from the load balancer group."
  }

  assert {
    condition     = aws_vpc_security_group_ingress_rule.app_from_alb.cidr_ipv4 == null
    error_message = "The application group must not accept traffic from an IP range."
  }

  assert {
    condition     = aws_vpc_security_group_egress_rule.app_to_db.cidr_ipv4 == "10.10.0.0/16" && aws_vpc_security_group_egress_rule.app_to_db.to_port == 5432
    error_message = "The application may reach PostgreSQL inside the VPC only."
  }
}
