# Backup policy module (AWS Backup)

Reusable Terraform module for the assessment architecture:

```text
PROD account
  Frankfurt (eu-central-1)                    Ireland (eu-west-1)
  plan + vault + key  ── cross-Region copy ── plan + vault + key
          │                                           │
          └──────────── cross-account copy ───────────┘
                                │
                                ▼
              Backup account — Frankfurt
              locked vault (WORM) + key
```

Both PROD regions back up resources tagged `ToBackup=true` and
`Owner=owner@eulerhermes.com`. Each region copies to the other region and to
the locked vault in the backup account.

This is an assessment implementation, not a production-hardened module.

## What it creates

- A backup vault encrypted with a rotating customer-managed KMS key.
- An optional Vault Lock (WORM) configuration.
- A backup plan with one or more rules (`schedule`, `delete_after`).
- Copy actions per rule (`destination_vault_arn`, destination KMS key, retention).
- A tag-based resource selection.
- An AWS Backup role with the AWS managed backup/restore/S3 policies and a
  small inline policy for KMS permissions.
- On the destination account: a vault policy and key policy that allow the
  source roles to copy in.

## YAML values

The module keeps typed Terraform inputs. The examples supply their values from
`04-backup-policy/variables/*.yaml` and decode them with `yamldecode(file(...))`.

## Usage

Frankfurt ([full example](../../examples/prod-frankfurt/main.tf)):

```hcl
module "prod_frankfurt" {
  source = "../../"
  name   = "prod-frankfurt"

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

Ireland ([full example](../../examples/prod-ireland/main.tf)) is the same with
`name = "prod-ireland"` and the copy destinations swapped.

Backup account ([full example](../../examples/backup-account/main.tf)):

```hcl
module "backup_account" {
  source             = "../../"
  name               = "prod-central-locked"
  create_backup_plan = false

  vault_lock = {
    min_retention_days  = 35
    max_retention_days  = 365
    changeable_for_days = 7
  }

  cross_account_copy_sources = [
    "arn:aws:iam::111111111111:role/prod-frankfurt-role",
    "arn:aws:iam::111111111111:role/prod-ireland-role",
  ]
}
```

## Deployment order

Copy actions need the destination vault and key ARNs:

1. Deploy the backup account. Keep its `vault_arn` and `kms_key_arn` outputs.
2. Deploy Frankfurt and Ireland with only their local rule (no `copy_actions`).
   Keep both `kms_key_arn` outputs.
3. Add the copy actions using those outputs and apply again.

In a real setup, the ARNs would come from remote state or `terraform_remote_state`
instead of being copied manually.

## Caveats

- Source and destination accounts must be in the **same AWS Organization**.
- Cross-account backup must be enabled in the Organizations management account.
- The destination vault must use a customer-managed KMS key. The AWS managed
  `aws/backup` key cannot be shared across accounts.
- Vault Lock in compliance mode is **irreversible** after the grace period.
  A locked vault cannot be deleted while it contains recovery points. Include
  `changeable_for_days` for compliance mode; omit it for governance mode.
- The destination vault's lock retention range must cover the copied retention
  (90 days here; the example uses 35–365).
- The backup account trusts both regional roles, so each PROD region creates
  its own role (`prod-frankfurt-role`, `prod-ireland-role`).

## Inputs

| Name | Purpose |
| --- | --- |
| `name` | Base name for the vault, plan, role and KMS alias. |
| `backup_rules` | Schedule, retention and optional copy actions. |
| `selection_tags` | Tag conditions; defaults to `ToBackup=true` and `Owner=owner@eulerhermes.com`. |
| `create_backup_plan` | Set `false` for a receive-only vault. |
| `vault_lock` | Optional WORM retention range and grace period. |
| `cross_account_copy_sources` | Source role ARNs allowed to copy into this vault. |
| `tags` | Tags applied to created resources. |

## Outputs

`vault_name`, `vault_arn`, `kms_key_arn`, `backup_role_arn`, `backup_plan_arn`.
