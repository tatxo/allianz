data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  vault_name = var.name
  plan_name  = "${var.name}-plan"
  role_name  = "${var.name}-role"

  copy_destination_kms_key_arns = distinct(flatten([
    for rule in var.backup_rules : [
      for copy in rule.copy_actions : copy.destination_kms_key_arn
    ]
  ]))

  selection_tags = {
    for key, value in var.selection_tags :
    (can(regex("^(aws:|tag:)", key)) ? key : "aws:ResourceTag/${key}") => value
  }

  managed_policy_arns = [
    "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup",
    "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores",
    "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForS3Backup",
    "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForS3Restore",
  ]

  kms_actions = [
    "kms:CreateGrant",
    "kms:Decrypt",
    "kms:DescribeKey",
    "kms:Encrypt",
    "kms:GenerateDataKey",
    "kms:GenerateDataKeyWithoutPlaintext",
    "kms:ReEncryptFrom",
    "kms:ReEncryptTo",
    "kms:RevokeGrant",
  ]

  kms_actions_with_retire = concat(local.kms_actions, ["kms:RetireGrant"])
}

# ---------------------------------------------------------------------------
# KMS key used by the vault and by copies into it.
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "kms" {
  statement {
    sid       = "AccountAdmin"
    effect    = "Allow"
    actions   = ["kms:*"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }

  statement {
    sid       = "AwsBackup"
    effect    = "Allow"
    actions   = local.kms_actions
    resources = ["*"]

    principals {
      type        = "Service"
      identifiers = ["backup.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }

    condition {
      test     = "StringLike"
      variable = "kms:ViaService"
      values   = ["backup.*.amazonaws.com"]
    }
  }

  # Allow source roles from other accounts to use this key for cross-account copies.
  dynamic "statement" {
    for_each = var.cross_account_copy_sources

    content {
      sid       = "CrossAccount${statement.key}"
      effect    = "Allow"
      actions   = local.kms_actions_with_retire
      resources = ["*"]

      principals {
        type        = "AWS"
        identifiers = [statement.value]
      }

      condition {
        test     = "StringLike"
        variable = "kms:ViaService"
        values   = ["backup.*.amazonaws.com"]
      }
    }
  }
}

resource "aws_kms_key" "this" {
  description             = "Backup vault key for ${local.vault_name}"
  enable_key_rotation     = true
  deletion_window_in_days = 7
  policy                  = data.aws_iam_policy_document.kms.json

  tags = merge(var.tags, {
    Name = "${local.vault_name}-kms"
  })
}

resource "aws_kms_alias" "this" {
  name          = "alias/${local.vault_name}"
  target_key_id = aws_kms_key.this.key_id
}

# ---------------------------------------------------------------------------
# Vault, optional Vault Lock and cross-account vault policy.
# ---------------------------------------------------------------------------

resource "aws_backup_vault" "this" {
  name        = local.vault_name
  kms_key_arn = aws_kms_key.this.arn

  tags = merge(var.tags, {
    Name = local.vault_name
  })
}

resource "aws_backup_vault_lock_configuration" "this" {
  count = var.vault_lock == null ? 0 : 1

  backup_vault_name   = aws_backup_vault.this.name
  min_retention_days  = try(var.vault_lock.min_retention_days, null)
  max_retention_days  = try(var.vault_lock.max_retention_days, null)
  changeable_for_days = try(var.vault_lock.changeable_for_days, null)
}

data "aws_iam_policy_document" "vault" {
  count = length(var.cross_account_copy_sources) > 0 ? 1 : 0

  statement {
    sid       = "CrossAccountCopy"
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

# ---------------------------------------------------------------------------
# Backup role, permissions and plan.
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "backup_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["backup.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_iam_role" "this" {
  count = var.create_backup_plan ? 1 : 0

  name               = local.role_name
  assume_role_policy = data.aws_iam_policy_document.backup_assume_role.json

  tags = merge(var.tags, {
    Name = local.role_name
  })
}

resource "aws_iam_role_policy_attachment" "managed" {
  for_each = var.create_backup_plan ? toset(local.managed_policy_arns) : toset([])

  role       = one(aws_iam_role.this[*].name)
  policy_arn = each.value
}

# The AWS managed backup policy already allows backup:Copy* and tag:GetResources.
# The inline policy only grants KMS access to the vault keys used for re-encryption.
data "aws_iam_policy_document" "backup_kms" {
  count = var.create_backup_plan ? 1 : 0

  statement {
    sid       = "UseKmsKeys"
    effect    = "Allow"
    actions   = local.kms_actions_with_retire
    resources = concat([aws_kms_key.this.arn], local.copy_destination_kms_key_arns)
  }
}

resource "aws_iam_role_policy" "backup_kms" {
  count = var.create_backup_plan ? 1 : 0

  name   = "${var.name}-backup-kms"
  role   = aws_iam_role.this[0].id
  policy = data.aws_iam_policy_document.backup_kms[0].json
}

resource "aws_backup_plan" "this" {
  count = var.create_backup_plan ? 1 : 0

  name = local.plan_name

  dynamic "rule" {
    for_each = var.backup_rules

    content {
      rule_name         = "rule-${rule.key}"
      target_vault_name = aws_backup_vault.this.name
      schedule          = rule.value.schedule
      start_window      = 60
      completion_window = 180

      lifecycle {
        delete_after = rule.value.delete_after
      }

      dynamic "copy_action" {
        for_each = rule.value.copy_actions

        content {
          destination_vault_arn = copy_action.value.destination_vault_arn

          lifecycle {
            delete_after = copy_action.value.delete_after
          }
        }
      }
    }
  }

  tags = merge(var.tags, {
    Name = local.plan_name
  })
}

resource "aws_backup_selection" "this" {
  count = var.create_backup_plan ? 1 : 0

  name         = "${local.plan_name}-selection"
  plan_id      = aws_backup_plan.this[0].id
  iam_role_arn = aws_iam_role.this[0].arn

  dynamic "condition" {
    for_each = local.selection_tags

    content {
      string_equals {
        key   = condition.key
        value = condition.value
      }
    }
  }
}
