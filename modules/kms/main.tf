# One multi-Region key. The replica key in the DR region has the same key ID and the
# same key material, so data encrypted in one region can be decrypted in the other.
resource "aws_kms_key" "primary" {
  region = var.primary_region

  description             = "Encrypts the ${var.name} database, its replica and its secret (multi-Region primary)"
  multi_region            = true
  enable_key_rotation     = true
  deletion_window_in_days = 7
}

resource "aws_kms_alias" "primary" {
  region = var.primary_region

  name          = "alias/${var.name}"
  target_key_id = aws_kms_key.primary.key_id
}

resource "aws_kms_replica_key" "dr" {
  region = var.dr_region

  description             = "Encrypts the ${var.name} database replica and its secret copy (multi-Region replica)"
  primary_key_arn         = aws_kms_key.primary.arn
  deletion_window_in_days = 7
}

resource "aws_kms_alias" "dr" {
  region = var.dr_region

  name          = "alias/${var.name}"
  target_key_id = aws_kms_replica_key.dr.key_id
}
