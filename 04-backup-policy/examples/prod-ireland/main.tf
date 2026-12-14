############################################################
# PROD account - Ireland (eu-west-1)
# Values come from variables/prod-ireland.yaml.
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

locals {
  config = yamldecode(file("${path.module}/../../../variables/prod-ireland.yaml"))
}

module "prod_ireland" {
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
  value = module.prod_ireland.vault_arn
}

output "kms_key_arn" {
  value = module.prod_ireland.kms_key_arn
}

output "backup_role_arn" {
  value = module.prod_ireland.backup_role_arn
}
