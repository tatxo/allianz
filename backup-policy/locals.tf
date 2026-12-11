locals {
  vault_name = coalesce(var.vault_name, "${var.name_prefix}-vault")
  plan_name  = coalesce(var.backup_plan_name, "${var.name_prefix}-plan")
  role_name  = coalesce(var.iam_role_name, "${var.name_prefix}-backup-role")

  iam_role_arn = var.create_iam_role ? one(aws_iam_role.this[*].arn) : var.iam_role_arn
  iam_role_name = var.create_iam_role ? one(aws_iam_role.this[*].name) : (
    var.iam_role_name != null ? var.iam_role_name : local.existing_role_name
  )

  existing_role_name = var.iam_role_arn != null ? element(reverse(split("/", var.iam_role_arn)), 0) : null

  kms_key_arn = var.create_kms_key ? one(aws_kms_key.this[*].arn) : var.kms_key_arn

  # A copy action is attached to a rule, so it inherits that rule's frequency.
  copy_actions = flatten([
    for rule in var.backup_rules : [
      for copy in rule.copy_actions : copy
    ]
  ])

  copy_destination_vault_arns = distinct([
    for copy in local.copy_actions : copy.destination_vault_arn
  ])

  copy_destination_kms_key_arns = distinct([
    for copy in local.copy_actions : copy.destination_kms_key_arn
    if copy.destination_kms_key_arn != null
  ])

  kms_actions = [
    "kms:CreateGrant",
    "kms:Decrypt",
    "kms:DescribeKey",
    "kms:Encrypt",
    "kms:GenerateDataKey",
    "kms:GenerateDataKeyWithoutPlaintext",
    "kms:ListGrants",
    "kms:ReEncryptFrom",
    "kms:ReEncryptTo",
    "kms:RetireGrant",
    "kms:RevokeGrant",
  ]

  # Keys may be plain tag names (prefixed with aws:ResourceTag/) or full
  # condition keys such as aws:ResourceTag/ToBackup.
  selection_tags = {
    for key, value in(var.selection_tags != null ? var.selection_tags : {
      ToBackup = "true"
      Owner    = var.owner_tag_value
    }) :
    (can(regex("^(aws:|tag:)", key)) ? key : "aws:ResourceTag/${key}") => value
  }

  local_retentions = [
    for rule in var.backup_rules : rule.lifecycle.delete_after
  ]

  managed_policy_arns = [
    "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup",
    "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores",
    "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForS3Backup",
    "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForS3Restore",
  ]
}
