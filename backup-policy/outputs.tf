output "vault_name" {
  description = "Name of the local backup vault."
  value       = aws_backup_vault.this.name
}

output "vault_arn" {
  description = "ARN of the local backup vault."
  value       = aws_backup_vault.this.arn
}

output "kms_key_arn" {
  description = "KMS key ARN used by the local backup vault."
  value       = local.kms_key_arn
}

output "backup_plan_id" {
  description = "ID of the backup plan, if created."
  value       = try(aws_backup_plan.this[0].id, null)
}

output "backup_plan_arn" {
  description = "ARN of the backup plan, if created."
  value       = try(aws_backup_plan.this[0].arn, null)
}

output "backup_role_arn" {
  description = "ARN of the AWS Backup service role in use."
  value       = local.iam_role_arn
}

output "backup_role_name" {
  description = "Name of the AWS Backup service role in use."
  value       = local.iam_role_name
}

output "selection_id" {
  description = "ID of the backup selection, if created."
  value       = try(aws_backup_selection.this[0].id, null)
}
