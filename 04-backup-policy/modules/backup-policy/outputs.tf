output "vault_name" {
  description = "Name of the backup vault."
  value       = aws_backup_vault.this.name
}

output "vault_arn" {
  description = "ARN of the backup vault."
  value       = aws_backup_vault.this.arn
}

output "kms_key_arn" {
  description = "ARN of the vault KMS key."
  value       = aws_kms_key.this.arn
}

output "backup_role_arn" {
  description = "ARN of the AWS Backup role, if a plan is created."
  value       = try(aws_iam_role.this[0].arn, null)
}

output "backup_plan_arn" {
  description = "ARN of the backup plan, if created."
  value       = try(aws_backup_plan.this[0].arn, null)
}
