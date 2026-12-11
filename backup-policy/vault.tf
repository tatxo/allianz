resource "aws_backup_vault" "this" {
  name        = local.vault_name
  kms_key_arn = local.kms_key_arn
  tags = merge(var.tags, {
    Name = local.vault_name
  })

  lifecycle {
    precondition {
      condition     = local.kms_key_arn != null
      error_message = "A vault KMS key is required. Set create_kms_key = true or provide kms_key_arn."
    }
  }
}

resource "aws_backup_vault_lock_configuration" "this" {
  count = var.vault_lock != null ? 1 : 0

  backup_vault_name   = aws_backup_vault.this.name
  min_retention_days  = try(var.vault_lock.min_retention_days, null)
  max_retention_days  = try(var.vault_lock.max_retention_days, null)
  changeable_for_days = try(var.vault_lock.changeable_for_days, null)
}

data "aws_iam_policy_document" "vault" {
  count = length(var.cross_account_copy_sources) > 0 ? 1 : 0

  statement {
    sid       = "AllowCrossAccountCopyIntoBackupVault"
    effect    = "Allow"
    actions   = ["backup:CopyIntoBackupVault"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = var.cross_account_copy_sources
    }
  }
}

resource "aws_backup_vault_policy" "this" {
  count = length(var.cross_account_copy_sources) > 0 ? 1 : 0

  backup_vault_name = aws_backup_vault.this.name
  policy            = data.aws_iam_policy_document.vault[0].json
}
