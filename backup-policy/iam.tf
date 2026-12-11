data "aws_iam_policy_document" "backup_assume_role" {
  statement {
    sid     = "AllowAwsBackupAssumeRole"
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
  count = var.create_iam_role ? 1 : 0

  name               = local.role_name
  assume_role_policy = data.aws_iam_policy_document.backup_assume_role.json

  tags = merge(var.tags, {
    Name = local.role_name
  })
}

resource "aws_iam_role_policy_attachment" "managed" {
  for_each = var.create_iam_role ? toset(local.managed_policy_arns) : toset([])

  role       = one(aws_iam_role.this[*].name)
  policy_arn = each.value
}

data "aws_iam_policy_document" "backup_role_copy" {
  count = var.create_backup_plan ? 1 : 0

  statement {
    sid       = "ResourceSelectionTags"
    effect    = "Allow"
    actions   = ["tag:GetResources"]
    resources = ["*"]
  }

  dynamic "statement" {
    for_each = length(local.copy_destination_vault_arns) > 0 ? [1] : []

    content {
      sid       = "CopyIntoDestinationVaults"
      effect    = "Allow"
      actions   = ["backup:CopyIntoBackupVault"]
      resources = local.copy_destination_vault_arns
    }
  }

  dynamic "statement" {
    for_each = length(local.copy_destination_vault_arns) > 0 ? [1] : []

    content {
      sid       = "CopyFromSourceVault"
      effect    = "Allow"
      actions   = ["backup:CopyFromBackupVault"]
      resources = ["*"]
    }
  }

  dynamic "statement" {
    for_each = local.kms_key_arn != null ? [local.kms_key_arn] : []

    content {
      sid       = "UseVaultKmsKey"
      effect    = "Allow"
      actions   = local.kms_actions
      resources = [statement.value]
    }
  }

  dynamic "statement" {
    for_each = local.copy_destination_kms_key_arns

    content {
      sid       = "UseCopyDestinationKmsKey${statement.key}"
      effect    = "Allow"
      actions   = local.kms_actions
      resources = [statement.value]
    }
  }
}

resource "aws_iam_role_policy" "backup_copy" {
  count = var.create_backup_plan ? 1 : 0

  name   = "${var.name_prefix}-backup-copy-${data.aws_region.current.region}"
  role   = local.iam_role_name
  policy = data.aws_iam_policy_document.backup_role_copy[0].json

  lifecycle {
    precondition {
      condition     = local.iam_role_name != null
      error_message = "Set iam_role_name when create_iam_role is false and a backup plan is created."
    }
  }
}
