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

Each example reads its values from `04-backup-policy/variables/`:

- `variables/prod-frankfurt.yaml`
- `variables/prod-ireland.yaml`
- `variables/backup-account.yaml`

Terraform still defines the typed inputs in the module; the YAML files only
supply values. The examples load them with:

```hcl
locals {
  config = yamldecode(file("${path.module}/../../variables/prod-frankfurt.yaml"))
}
```

## Architecture

- **PROD Frankfurt and Ireland** each have a plan, vault and customer-managed
  KMS key. Resources are selected by the tags `ToBackup=true` and
  `Owner=owner@eulerhermes.com`.
- Each region copies backups to the other region and to the locked vault in the
  backup account.
- The **backup account in Frankfurt** has a receive-only vault protected by
  Vault Lock (WORM), with a vault policy and key policy that trust both PROD
  regional roles.

## Usage

```hcl
module "prod_frankfurt" {
  source = "../../modules/backup-policy"

  name = "prod-frankfurt"

  backup_rules = [{
    schedule     = "cron(0 5 * * ? *)"
    delete_after = 35

    copy_actions = [
      {
        destination_vault_arn   = "arn:aws:backup:eu-west-1:111111111111:backup-vault:prod-ireland"
        destination_kms_key_arn = "<ireland-kms-key-arn>"
        delete_after            = 35
      },
      {
        destination_vault_arn   = "arn:aws:backup:eu-central-1:222222222222:backup-vault:prod-central-locked"
        destination_kms_key_arn = "<backup-account-kms-key-arn>"
        delete_after            = 90
      },
    ]
  }]
}
```

See the [module README](modules/backup-policy/README.md) for inputs, outputs and
caveats, and the three [examples](examples) for complete configurations.

## Deployment order

Copy actions need the destination vault and key ARNs:

1. Deploy the backup account and keep its `vault_arn` and `kms_key_arn`.
2. Deploy Frankfurt and Ireland with only their local rules, then keep both
   `kms_key_arn` outputs.
3. Add the copy actions using those ARNs and apply again.

This is an assessment implementation, not a production-hardened module.
