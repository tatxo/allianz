variable "name" {
  description = "Base name for the vault, plan, role and KMS alias."
  type        = string
}

variable "backup_rules" {
  description = "Backup rules. Each rule may copy backups to other vaults."
  type = list(object({
    schedule     = string
    delete_after = number
    copy_actions = optional(list(object({
      destination_vault_arn   = string
      destination_kms_key_arn = string
      delete_after            = number
    })), [])
  }))

  default = [{
    schedule     = "cron(0 5 * * ? *)"
    delete_after = 35
  }]
  nullable = false

  validation {
    condition     = length(var.backup_rules) > 0
    error_message = "At least one backup rule is required."
  }
}

variable "selection_tags" {
  description = "Tags used to select resources. Plain tag names are prefixed with aws:ResourceTag/."
  type        = map(string)

  default = {
    ToBackup = "true"
    Owner    = "owner@allianz-trade.com"
  }
  nullable = false

  validation {
    condition     = length(var.selection_tags) > 0
    error_message = "At least one selection tag is required."
  }
}

variable "create_backup_plan" {
  description = "Create the plan, role and selection. Set false for a vault that only receives copies."
  type        = bool
  default     = true
}

variable "vault_lock" {
  description = "Optional Vault Lock configuration (WORM)."
  type = object({
    min_retention_days  = number
    max_retention_days  = number
    changeable_for_days = optional(number)
  })
  default = null
}

variable "cross_account_copy_sources" {
  description = "Source IAM role ARNs allowed to copy into this vault (destination account only)."
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Tags applied to all created resources."
  type        = map(string)
  default     = {}
}
