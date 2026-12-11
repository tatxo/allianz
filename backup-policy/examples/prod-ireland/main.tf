############################################################
# PROD account - Ireland (eu-west-1)
# Secondary regional plan. It reuses the account-level backup
# role created by the Frankfurt deployment, copies to the
# Frankfurt vault and cross-account to the backup account.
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
  region = "eu-west-1"
}

variable "prod_account_id" {
  type    = string
  default = "111111111111"
}

variable "backup_account_id" {
  type    = string
  default = "222222222222"
}

# Outputs from examples/prod-frankfurt and examples/backup-account.
variable "frankfurt_kms_key_arn" {
  type    = string
  default = "arn:aws:kms:eu-central-1:111111111111:key/00000000-0000-0000-0000-000000000003"
}

variable "backup_account_kms_key_arn" {
  type    = string
  default = "arn:aws:kms:eu-central-1:222222222222:key/00000000-0000-0000-0000-000000000002"
}

locals {
  role_name            = "prod-backup-role"
  frankfurt_vault_name = "prod-frankfurt"
  backup_vault_name    = "prod-central-locked"
}

module "prod_ireland" {
  source = "../../"

  name_prefix     = "prod-ireland"
  vault_name      = "prod-ireland"
  create_iam_role = false
  iam_role_name   = local.role_name
  iam_role_arn    = "arn:aws:iam::${var.prod_account_id}:role/${local.role_name}"

  backup_rules = [{
    name              = "daily"
    schedule          = "cron(0 5 * * ? *)"
    start_window      = 60
    completion_window = 180

    lifecycle = {
      delete_after = 35
    }

    copy_actions = [
      {
        destination_vault_arn   = "arn:aws:backup:eu-central-1:${var.prod_account_id}:backup-vault:${local.frankfurt_vault_name}"
        destination_kms_key_arn = var.frankfurt_kms_key_arn
        lifecycle = {
          delete_after = 35
        }
      },
      {
        destination_vault_arn   = "arn:aws:backup:eu-central-1:${var.backup_account_id}:backup-vault:${local.backup_vault_name}"
        destination_kms_key_arn = var.backup_account_kms_key_arn
        cross_account           = true
        lifecycle = {
          delete_after = 90
        }
      },
    ]
  }]

  selection_tags = {
    ToBackup = "true"
    Owner    = "owner@eulerhermes.com"
  }

  tags = {
    Environment = "prod"
    ManagedBy   = "terraform"
  }
}

output "vault_arn" {
  value = module.prod_ireland.vault_arn
}

output "kms_key_arn" {
  value = module.prod_ireland.kms_key_arn
}
