############################################################
# Backup account - Frankfurt (eu-central-1)
# Locked (WORM) destination vault. It receives cross-account
# copies from both PROD regions. No local backup plan.
############################################################

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "eu-central-1"
}

variable "prod_account_id" {
  type    = string
  default = "111111111111"
}

variable "prod_backup_role_name" {
  type    = string
  default = "prod-backup-role"
}

module "backup_account" {
  source = "../../"

  name_prefix        = "backup-account"
  vault_name         = "prod-central-locked"
  create_backup_plan = false
  create_iam_role    = false

  # WORM: after the grace period neither AWS Backup nor account
  # administrators can shorten retention or delete the vault.
  vault_lock = {
    min_retention_days  = 35
    max_retention_days  = 365
    changeable_for_days = 7
  }

  # Both PROD regions use the same account-level role.
  cross_account_copy_sources = [
    "arn:aws:iam::${var.prod_account_id}:role/${var.prod_backup_role_name}",
  ]

  tags = {
    Environment = "prod"
    ManagedBy   = "terraform"
    Purpose     = "immutable-backup"
  }
}

output "vault_arn" {
  value = module.backup_account.vault_arn
}

output "kms_key_arn" {
  value = module.backup_account.kms_key_arn
}
