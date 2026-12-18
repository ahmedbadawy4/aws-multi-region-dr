# One provider. Every regional resource sets its own `region`, so the DR region needs no
# second provider configuration.
provider "aws" {
  region = var.primary_region

  default_tags {
    tags = {
      Application = var.application
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}
