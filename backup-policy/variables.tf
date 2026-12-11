variable "name_prefix" {
  description = "Prefix used for plan, role and default vault names."
  type        = string
}

variable "vault_name" {
  description = "Name of the local backup vault. Defaults to <name_prefix>-vault."
  type        = string
  default     = null
}

variable "backup_plan_name" {
  description = "Name of the backup plan. Defaults to <name_prefix>-plan."
  type        = string
  default     = null
}

variable "create_backup_plan" {
  description = "Create a backup plan and selection in this account/region. Set false for a vault that only receives copies."
  type        = bool
  default     = true
}

variable "create_iam_role" {
  description = "Create the AWS Backup service role. Set false when the account-level role is created by another region deployment."
  type        = bool
  default     = true
}

variable "iam_role_name" {
  description = "Existing role name. Defaults to the name extracted from iam_role_arn when create_iam_role is false."
  type        = string
  default     = null
}

variable "iam_role_arn" {
  description = "Existing role ARN. Required when create_iam_role is false."
  type        = string
  default     = null

  validation {
    condition     = var.iam_role_arn == null || can(regex("^arn:aws[a-zA-Z-]*:iam::[0-9]{12}:role/.+$", var.iam_role_arn))
    error_message = "iam_role_arn must be a valid IAM role ARN."
  }
}

variable "create_kms_key" {
  description = "Create a customer-managed KMS key for the vault. Disable only when kms_key_arn is supplied."
  type        = bool
  default     = true
}

variable "kms_key_arn" {
  description = "Existing KMS key ARN for the vault. Required when create_kms_key is false."
  type        = string
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-zA-Z-]*:kms:[a-z0-9-]+:[0-9]{12}:key/.+$", var.kms_key_arn))
    error_message = "kms_key_arn must be a valid KMS key ARN."
  }
}

variable "kms_key_deletion_window_in_days" {
  description = "Waiting period before the KMS key is deleted."
  type        = number
  default     = 30

  validation {
    condition     = var.kms_key_deletion_window_in_days >= 7 && var.kms_key_deletion_window_in_days <= 30
    error_message = "KMS deletion window must be between 7 and 30 days."
  }
}

variable "backup_rules" {
  description = <<-EOT
    Backup rules. Each rule defines its own frequency, retention and optional copy actions.
    Copy retention/keys must be defined per destination because copies are re-encrypted
    with the destination vault KMS key.
  EOT
  type = list(object({
    name                         = string
    schedule                     = string
    schedule_expression_timezone = optional(string)
    start_window                 = optional(number, 60)
    completion_window            = optional(number, 180)
    enable_continuous_backup     = optional(bool, false)
    lifecycle = object({
      delete_after                              = number
      cold_storage_after                        = optional(number)
      opt_in_to_archive_for_supported_resources = optional(bool)
    })
    recovery_point_tags = optional(map(string), {})
    copy_actions = optional(list(object({
      destination_vault_arn   = string
      destination_kms_key_arn = optional(string)
      cross_account           = optional(bool, false)
      lifecycle = object({
        delete_after                              = number
        cold_storage_after                        = optional(number)
        opt_in_to_archive_for_supported_resources = optional(bool)
      })
    })), [])
  }))

  default = [{
    name     = "daily"
    schedule = "cron(0 5 * * ? *)"
    lifecycle = {
      delete_after = 35
    }
  }]

  validation {
    condition     = length(var.backup_rules) > 0
    error_message = "At least one backup rule is required."
  }

  validation {
    condition     = length(distinct([for rule in var.backup_rules : rule.name])) == length(var.backup_rules)
    error_message = "Backup rule names must be unique."
  }

  validation {
    condition = alltrue(flatten([
      for rule in var.backup_rules : [
        rule.lifecycle.cold_storage_after == null ||
        rule.lifecycle.delete_after >= rule.lifecycle.cold_storage_after + 90
      ]
    ]))
    error_message = "delete_after must be at least 90 days after cold_storage_after (AWS Backup cold-storage minimum)."
  }

  validation {
    condition = alltrue(flatten([
      for rule in var.backup_rules : [
        for copy in rule.copy_actions : (
          copy.lifecycle.cold_storage_after == null ||
          copy.lifecycle.delete_after >= copy.lifecycle.cold_storage_after + 90
        )
      ]
    ]))
    error_message = "Copy delete_after must be at least 90 days after cold_storage_after (AWS Backup cold-storage minimum)."
  }

  validation {
    condition = alltrue(flatten([
      for rule in var.backup_rules : [
        for copy in rule.copy_actions : can(regex("^arn:aws[a-zA-Z-]*:backup:[a-z0-9-]+:[0-9]{12}:backup-vault:.+$", copy.destination_vault_arn))
      ]
    ]))
    error_message = "destination_vault_arn must be a valid AWS Backup vault ARN."
  }

  validation {
    condition = alltrue(flatten([
      for rule in var.backup_rules : [
        for copy in rule.copy_actions : can(regex("^arn:aws[a-zA-Z-]*:kms:[a-z0-9-]+:[0-9]{12}:key/.+$", copy.destination_kms_key_arn))
      ]
    ]))
    error_message = "destination_kms_key_arn must be a valid KMS key ARN."
  }

  validation {
    condition = alltrue(flatten([
      for rule in var.backup_rules : [
        for copy in rule.copy_actions : copy.destination_kms_key_arn != null
      ]
    ]))
    error_message = "destination_kms_key_arn is required for every copy action so the backup role can use the destination vault key."
  }

  validation {
    condition = alltrue(flatten([
      for rule in var.backup_rules : [
        for copy in rule.copy_actions : !copy.cross_account || copy.lifecycle.cold_storage_after == null
      ]
    ]))
    error_message = "AWS Backup does not support cold storage for cross-account copies."
  }
}

variable "owner_tag_value" {
  description = "Owner tag value used by the default resource selection."
  type        = string
  default     = "owner@eulerhermes.com"
}

variable "selection_tags" {
  description = "Tag conditions used to select supported resources. Keys may be tag names (prefixed with aws:ResourceTag/) or full condition keys. Defaults to ToBackup=true and Owner=<owner_tag_value>."
  type        = map(string)
  default     = null
}

variable "selection_resources" {
  description = "Optional explicit resource ARNs to back up, in addition to the tag selection."
  type        = list(string)
  default     = []
}

variable "selection_not_resources" {
  description = "Optional resource ARNs to exclude from the selection."
  type        = list(string)
  default     = []
}

variable "cross_account_copy_sources" {
  description = "IAM role ARNs from source accounts allowed to copy backups into this vault. Used on the destination (backup) account only."
  type        = list(string)
  default     = []

  validation {
    condition = alltrue([
      for arn in var.cross_account_copy_sources : can(regex("^arn:aws[a-zA-Z-]*:iam::[0-9]{12}:role/.+$", arn))
    ])
    error_message = "Each cross-account source must be a valid IAM role ARN."
  }
}

variable "vault_lock" {
  description = <<-EOT
    Vault Lock configuration. Set changeable_for_days (3-36500) to create a
    compliance-mode lock; after the grace period the vault is immutable (WORM).
    Omit changeable_for_days to create a governance-mode lock, which privileged
    users can still remove. Compliance mode is irreversible after the grace time.
  EOT
  type = object({
    min_retention_days  = number
    max_retention_days  = number
    changeable_for_days = optional(number)
  })
  default = null

  validation {
    condition = var.vault_lock == null || (
      var.vault_lock.min_retention_days >= 1 &&
      var.vault_lock.min_retention_days <= 36500 &&
      var.vault_lock.max_retention_days >= var.vault_lock.min_retention_days &&
      var.vault_lock.max_retention_days <= 36500 &&
      (
        var.vault_lock.changeable_for_days == null ||
        (var.vault_lock.changeable_for_days >= 3 && var.vault_lock.changeable_for_days <= 36500)
      )
    )
    error_message = "Vault Lock requires 1 <= min_retention_days <= max_retention_days <= 36500 and, if set, changeable_for_days between 3 and 36500."
  }
}

variable "tags" {
  description = "Tags applied to all created resources."
  type        = map(string)
  default     = {}
}
