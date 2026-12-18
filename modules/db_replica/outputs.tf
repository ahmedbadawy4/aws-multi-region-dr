output "identifier" {
  description = "Identifier of the replica. After a promotion it keeps the same identifier."
  value       = aws_db_instance.this.identifier
}

output "address" {
  description = "Host name of the replica. After a promotion it keeps the same host name."
  value       = aws_db_instance.this.address
}

output "port" {
  description = "Port of the replica."
  value       = aws_db_instance.this.port
}
