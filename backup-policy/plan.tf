resource "aws_backup_plan" "this" {
  count = var.create_backup_plan ? 1 : 0

  name = local.plan_name

  dynamic "rule" {
    for_each = { for rule in var.backup_rules : rule.name => rule }

    content {
      rule_name                    = rule.value.name
      target_vault_name            = aws_backup_vault.this.name
      schedule                     = rule.value.schedule
      schedule_expression_timezone = rule.value.schedule_expression_timezone
      start_window                 = rule.value.start_window
      completion_window            = rule.value.completion_window
      enable_continuous_backup     = rule.value.enable_continuous_backup
      recovery_point_tags          = merge(var.tags, rule.value.recovery_point_tags)

      lifecycle {
        delete_after                              = rule.value.lifecycle.delete_after
        cold_storage_after                        = rule.value.lifecycle.cold_storage_after
        opt_in_to_archive_for_supported_resources = rule.value.lifecycle.opt_in_to_archive_for_supported_resources
      }

      dynamic "copy_action" {
        for_each = { for index, copy in rule.value.copy_actions : index => copy }

        content {
          destination_vault_arn = copy_action.value.destination_vault_arn

          lifecycle {
            delete_after                              = copy_action.value.lifecycle.delete_after
            cold_storage_after                        = copy_action.value.lifecycle.cold_storage_after
            opt_in_to_archive_for_supported_resources = copy_action.value.lifecycle.opt_in_to_archive_for_supported_resources
          }
        }
      }
    }
  }

  tags = merge(var.tags, {
    Name = local.plan_name
  })

  depends_on = [
    aws_backup_vault_lock_configuration.this,
    aws_backup_vault_policy.this,
  ]

  lifecycle {
    precondition {
      condition     = local.iam_role_arn != null
      error_message = "Set iam_role_arn when create_iam_role is false and a backup plan is created."
    }

    precondition {
      condition = var.vault_lock == null || (
        try(var.vault_lock.max_retention_days, 0) >= max(local.local_retentions...) &&
        try(var.vault_lock.min_retention_days, 0) <= min(local.local_retentions...)
      )
      error_message = "Vault Lock retention range must cover every local rule retention in this vault."
    }

    precondition {
      condition = alltrue(flatten([
        for rule in var.backup_rules : [
          for copy in rule.copy_actions : (
            copy.cross_account == (try(split(":", copy.destination_vault_arn)[4], "") != data.aws_caller_identity.current.account_id) &&
            (copy.lifecycle.cold_storage_after == null || !copy.cross_account)
          )
        ]
      ]))
      error_message = "cross_account must match the destination vault account, and cross-account copies cannot use cold storage."
    }
  }
}

resource "aws_backup_selection" "this" {
  count = var.create_backup_plan ? 1 : 0

  name         = "${local.plan_name}-selection"
  plan_id      = aws_backup_plan.this[0].id
  iam_role_arn = local.iam_role_arn

  resources     = var.selection_resources
  not_resources = var.selection_not_resources

  dynamic "condition" {
    for_each = local.selection_tags

    content {
      string_equals {
        key   = condition.key
        value = condition.value
      }
    }
  }

  lifecycle {
    precondition {
      condition     = length(var.selection_resources) > 0 || length(local.selection_tags) > 0
      error_message = "Set selection_tags or selection_resources so the backup plan has resources to protect."
    }
  }
}
