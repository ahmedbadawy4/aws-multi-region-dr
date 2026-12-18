output "name" {
  description = "Name of the secret. The same name exists in both regions."
  value       = aws_secretsmanager_secret.db.name
}
