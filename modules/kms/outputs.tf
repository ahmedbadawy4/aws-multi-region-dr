output "primary_key_arn" {
  description = "ARN of the primary key."
  value       = aws_kms_key.primary.arn
}

output "dr_key_arn" {
  description = "ARN of the replica key in the DR region."
  value       = aws_kms_replica_key.dr.arn
}
