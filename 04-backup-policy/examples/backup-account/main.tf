############################################################
# Backup account - Frankfurt (eu-central-1)
# Values come from variables/backup-account.yaml.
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

locals {
  config = yamldecode(file("${path.module}/../../../variables/backup-account.yaml"))
}

module "backup_account" {
  source = "../../modules/backup-policy"

  name                       = local.config.name
  backup_rules               = try(local.config.backup_rules, null)
  selection_tags             = try(local.config.selection_tags, null)
  create_backup_plan         = try(local.config.create_backup_plan, true)
  vault_lock                 = try(local.config.vault_lock, null)
  cross_account_copy_sources = try(local.config.cross_account_copy_sources, [])
  tags                       = try(local.config.tags, {})
}

output "vault_arn" {
  value = module.backup_account.vault_arn
}

output "kms_key_arn" {
  value = module.backup_account.kms_key_arn
}
