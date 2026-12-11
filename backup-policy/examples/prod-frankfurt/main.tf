############################################################
# PROD account - Frankfurt (eu-central-1)
# Primary backup plan + local vault + cross-Region copy to
# Ireland + cross-account copy to the backup account.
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

variable "backup_account_id" {
  type    = string
  default = "222222222222"
}

# Outputs from examples/prod-ireland and examples/backup-account.
variable "ireland_kms_key_arn" {
  type    = string
  default = "arn:aws:kms:eu-west-1:111111111111:key/00000000-0000-0000-0000-000000000001"
}

variable "backup_account_kms_key_arn" {
  type    = string
  default = "arn:aws:kms:eu-central-1:222222222222:key/00000000-0000-0000-0000-000000000002"
}

locals {
  role_name          = "prod-backup-role"
  ireland_vault_name = "prod-ireland"
  backup_vault_name  = "prod-central-locked"
}

module "prod_frankfurt" {
  source = "../../"

  name_prefix   = "prod-frankfurt"
  vault_name    = "prod-frankfurt"
  iam_role_name = local.role_name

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
        destination_vault_arn   = "arn:aws:backup:eu-west-1:${var.prod_account_id}:backup-vault:${local.ireland_vault_name}"
        destination_kms_key_arn = var.ireland_kms_key_arn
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
  value = module.prod_frankfurt.vault_arn
}

output "kms_key_arn" {
  value = module.prod_frankfurt.kms_key_arn
}

output "backup_role_arn" {
  value = module.prod_frankfurt.backup_role_arn
}
