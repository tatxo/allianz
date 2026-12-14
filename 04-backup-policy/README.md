# 04 — Backup policy (AWS Backup)

Terraform implementation of the AWS Backup assessment architecture. The reusable
code lives in `modules/backup-policy`; the three deployments are separate root
configurations under `examples/`.

## Layout

```text
04-backup-policy/
├── modules/
│   └── backup-policy/        reusable module
├── examples/
│   ├── prod-frankfurt/       PROD plan, vault and copies
│   ├── prod-ireland/         PROD plan, vault and copies
│   └── backup-account/       locked receive-only vault
└── variables/
    ├── prod-frankfurt.yaml   YAML values for each example
    ├── prod-ireland.yaml
    └── backup-account.yaml
```

## YAML configuration

Each example reads its matching YAML file and passes the values to the module:

```hcl
locals {
  config = yamldecode(file("${path.module}/../../variables/prod-frankfurt.yaml"))
}

module "prod_frankfurt" {
  source = "../../modules/backup-policy"

  name           = local.config.name
  backup_rules   = try(local.config.backup_rules, null)
  selection_tags = try(local.config.selection_tags, null)
  tags           = try(local.config.tags, {})
}
```

`variables.tf` declares the typed inputs. The YAML files contain only values
that differ from the module defaults; omitted keys fall back to those defaults.

## Architecture

- **PROD Frankfurt and Ireland** each have a plan, vault and customer-managed
  KMS key. Resources are selected by the tags `ToBackup=true` and
  `Owner=owner@allianz-trade.com`.
- Each region copies backups to the other region and to the locked vault in the
  backup account.
- The **backup account in Frankfurt** has a receive-only vault protected by
  Vault Lock (WORM), with a vault policy and key policy that trust both PROD
  regional roles.

See the three [examples](examples) for complete configurations.

## Deployment order

Copy actions need the destination vault and key ARNs:

1. Deploy the backup account and keep its `vault_arn` and `kms_key_arn`.
2. Deploy Frankfurt and Ireland with only their local rules, then keep both
   `kms_key_arn` outputs.
3. Add the copy actions using those ARNs and apply again.

## Retention considerations

Note that 35 and 90 days retention are reasonable for operational recovery purposes but might be insufficient for regulatory compliance. For example, PCI DSS requires 1 year retention for audit logs, and GDPR requires 10 years retention for financial records. Considering that the vault cannot hold anything longer than a year, regulatory compliance might require other solutions, like S3 Glacier or S3 Glacier Deep Archive, which can be integrated with AWS Backup.
