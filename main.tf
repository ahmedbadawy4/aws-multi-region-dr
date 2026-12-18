locals {
  name = "${var.environment}-${var.application}"
}

# --- Encryption ---------------------------------------------------------------------

module "kms" {
  source = "./modules/kms"

  name           = local.name
  primary_region = var.primary_region
  dr_region      = var.dr_region
}

# --- Networks, one per region -------------------------------------------------------

module "network_primary" {
  source = "./modules/network"

  name   = "${local.name}-primary"
  region = var.primary_region
  cidr   = var.primary_vpc_cidr
}

module "network_dr" {
  source = "./modules/network"

  name   = "${local.name}-dr"
  region = var.dr_region
  cidr   = var.dr_vpc_cidr
}

# --- Data: primary, replica and credentials -----------------------------------------

module "secret" {
  source = "./modules/secret"

  name                = local.name
  primary_region      = var.primary_region
  dr_region           = var.dr_region
  primary_kms_key_arn = module.kms.primary_key_arn
  dr_kms_key_arn      = module.kms.dr_key_arn
  username            = var.db_username
  db_name             = var.db_name
  password            = var.db_password
  password_version    = var.db_password_version
}

module "db_primary" {
  source = "./modules/db_primary"

  identifier              = "${local.name}-primary"
  region                  = var.primary_region
  vpc_id                  = module.network_primary.vpc_id
  subnet_ids              = module.network_primary.private_subnet_ids
  app_security_group_id   = module.network_primary.app_security_group_id
  kms_key_arn             = module.kms.primary_key_arn
  instance_class          = var.db_instance_class
  allocated_storage       = var.db_allocated_storage
  multi_az                = var.db_multi_az
  db_name                 = var.db_name
  username                = var.db_username
  password                = var.db_password
  password_version        = var.db_password_version
  backup_retention_period = var.backup_retention_days
  deletion_protection     = var.deletion_protection
}

module "db_replica" {
  source = "./modules/db_replica"

  identifier              = "${local.name}-dr"
  region                  = var.dr_region
  vpc_id                  = module.network_dr.vpc_id
  subnet_ids              = module.network_dr.private_subnet_ids
  app_security_group_id   = module.network_dr.app_security_group_id
  source_db_arn           = module.db_primary.arn
  kms_key_arn             = module.kms.dr_key_arn
  instance_class          = var.db_instance_class
  backup_retention_period = var.backup_retention_days
  rpo_seconds             = var.rpo_seconds
  alarm_topic_arns        = var.alarm_topic_arns
  deletion_protection     = var.deletion_protection
}

# --- Web tiers ----------------------------------------------------------------------

module "web_primary" {
  source = "./modules/web"

  name                  = "${local.name}-primary"
  region                = var.primary_region
  role                  = "primary"
  vpc_id                = module.network_primary.vpc_id
  public_subnet_ids     = module.network_primary.public_subnet_ids
  private_subnet_ids    = module.network_primary.private_subnet_ids
  alb_security_group_id = module.network_primary.alb_security_group_id
  app_security_group_id = module.network_primary.app_security_group_id
  certificate_arn       = var.primary_certificate_arn
  instance_type         = var.instance_type
  min_size              = var.primary_capacity
  desired_capacity      = var.primary_capacity
  max_size              = var.primary_capacity * 2
  db_host               = module.db_primary.address
  db_port               = module.db_primary.port
  secret_name           = module.secret.name
  kms_key_arn           = module.kms.primary_key_arn
  deletion_protection   = var.deletion_protection
}

# The standby runs a small, warm copy. It can grow to the primary size during a failover.
module "web_standby" {
  source = "./modules/web"

  name                  = "${local.name}-dr"
  region                = var.dr_region
  role                  = "standby"
  vpc_id                = module.network_dr.vpc_id
  public_subnet_ids     = module.network_dr.public_subnet_ids
  private_subnet_ids    = module.network_dr.private_subnet_ids
  alb_security_group_id = module.network_dr.alb_security_group_id
  app_security_group_id = module.network_dr.app_security_group_id
  certificate_arn       = var.dr_certificate_arn
  instance_type         = var.instance_type
  min_size              = var.standby_capacity
  desired_capacity      = var.standby_capacity
  max_size              = max(var.primary_capacity * 2, var.standby_capacity)
  db_host               = module.db_replica.address
  db_port               = module.db_replica.port
  secret_name           = module.secret.name
  kms_key_arn           = module.kms.dr_key_arn
  deletion_protection   = var.deletion_protection
}

# --- DNS failover -------------------------------------------------------------------

module "dns" {
  source = "./modules/dns"

  name                 = local.name
  zone_id              = var.zone_id
  record_name          = var.record_name
  primary_alb_dns_name = module.web_primary.alb_dns_name
  primary_alb_zone_id  = module.web_primary.alb_zone_id
  standby_alb_dns_name = module.web_standby.alb_dns_name
  standby_alb_zone_id  = module.web_standby.alb_zone_id
  request_interval     = var.health_check_interval
  failure_threshold    = var.health_check_failures
}
