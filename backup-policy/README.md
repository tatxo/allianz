# Backup policy — AWS Backup

Terraform module for the validated AWS Backup architecture:

```text
PROD account (111111111111)
  eu-central-1 (Frankfurt)                         eu-west-1 (Ireland)
  ┌─────────────────────────────┐                  ┌─────────────────────────────┐
  │ Backup plan (daily 05:00)   │  cross-Region    │ Backup plan (daily 05:00)   │
  │ Resource selection by tags  │ ───────────────► │ Vault + CMK                 │
  │ Vault + CMK                 │ ◄─────────────── │                             │
  └──────────────┬──────────────┘                  └──────────────┬──────────────┘
                 │ cross-account                                  │ cross-account
                 ▼                                                ▼
        ┌──────────────────────────────────────────────────────────────┐
        │ Backup account (222222222222) — Frankfurt, eu-central-1      │
        │ Vault Lock (WORM) + CMK + vault/key resource policies        │
        └──────────────────────────────────────────────────────────────┘
```

Both PROD regions run a local plan. Each plan copies to the other PROD region
(cross-Region) and to the locked vault in the backup account (cross-account).
The backup-account vault therefore receives copies from both PROD regions.

## What the module creates

- One backup vault encrypted with a customer-managed KMS key (`enable_key_rotation = true`).
- Optional **Vault Lock** (`min_retention_days`, `max_retention_days`, `changeable_for_days`) for WORM/compliance or governance mode.
- A backup plan with one or more rules:
  - `schedule` / `schedule_expression_timezone` (frequency),
  - `lifecycle.delete_after` (retention),
  - optional cold storage,
  - copy actions with their own destination vault, KMS key and retention.
    A copy action inherits the frequency of the rule it belongs to.
- A tag-based resource selection for supported AWS Backup resource types.
- An AWS Backup service role with the AWS managed backup/restore/S3 policies and a
  least-privilege inline policy for cross-Region/account copy and KMS use.
- Vault and KMS key resource policies that allow the PROD role to copy into the
  destination vault/key (destination account configuration).

## Requirements and caveats

- Source and destination accounts must belong to the **same AWS Organization**.
- The Organizations **management account must enable cross-account backup**
  (`UpdateGlobalSettings` / AWS Backup console → Settings).
- The destination account/region should have the AWS Backup service-linked role
  (`AWSServiceRoleForBackup`). AWS creates it automatically the first time AWS
  Backup is used there; initialising AWS Backup in the backup account before the
  first copy avoids failed jobs.
- The destination vault must **not** be the default vault and must use a
  customer-managed KMS key; the AWS managed `aws/backup` key cannot be shared
  across accounts.
- Cross-account copies **do not support cold storage**. The module rejects that
  combination.
- Vault Lock in **compliance mode** is irreversible after the grace period. Set
  `changeable_for_days` (3–36,500) to create compliance mode; omit it for
  governance mode, which privileged users can still remove. Test retention and
  grace values in a non-production account first. A compliance-locked vault
  cannot be destroyed while it contains recovery points.
- A destination vault lock must allow every retention copied into it. Example:
  source copy retention 90 days → `min_retention_days` ≤ 90 and
  `max_retention_days` ≥ 90 (35/365 in the example).
- If source resources are encrypted with a CMK, share that key with the backup
  account if restores must be performed there.
- When `create_kms_key = false`, the existing key policy must allow AWS Backup
  and the source role ARNs from `cross_account_copy_sources`; the module manages
  those statements only for keys it creates.

## Usage

### PROD account — Frankfurt (primary region)

```hcl
module "prod_frankfurt" {
  source = "../../backup-policy"

  name_prefix   = "prod-frankfurt"
  vault_name    = "prod-frankfurt"
  iam_role_name = "prod-backup-role"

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
        # Cross-Region copy
        destination_vault_arn   = "arn:aws:backup:eu-west-1:111111111111:backup-vault:prod-ireland"
        destination_kms_key_arn = "<prod-ireland-kms-key-arn>"
        lifecycle = {
          delete_after = 35
        }
      },
      {
        # Cross-account copy (Frankfurt backup account)
        destination_vault_arn   = "arn:aws:backup:eu-central-1:222222222222:backup-vault:prod-central-locked"
        destination_kms_key_arn = "<backup-account-kms-key-arn>"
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
}
```

### PROD account — Ireland (secondary region)

Ireland uses the **same account-level role** created by Frankfurt, so it does not
create another role. Deploy Frankfurt first or create the role in a shared IAM
stack.

```hcl
module "prod_ireland" {
  source = "../../backup-policy"

  name_prefix     = "prod-ireland"
  vault_name      = "prod-ireland"
  create_iam_role = false
  iam_role_name   = "prod-backup-role"
  iam_role_arn    = "arn:aws:iam::111111111111:role/prod-backup-role"

  # ...same rules; copy to the Frankfurt vault and to the backup account...
}
```

### Backup account — Frankfurt (locked vault)

```hcl
module "backup_account" {
  source = "../../backup-policy"

  name_prefix        = "backup-account"
  vault_name         = "prod-central-locked"
  create_backup_plan = false
  create_iam_role    = false

  vault_lock = {
    min_retention_days  = 35
    max_retention_days  = 365
    changeable_for_days = 7 # compliance mode with 7-day grace; omit for governance mode
  }

  cross_account_copy_sources = [
    "arn:aws:iam::111111111111:role/prod-backup-role",
  ]
}
```

Example configurations: [`examples/prod-frankfurt`](examples/prod-frankfurt),
[`examples/prod-ireland`](examples/prod-ireland) and
[`examples/backup-account`](examples/backup-account). Replace the placeholder
account IDs and KMS key ARNs with the values from the previous stages.

## Deployment order

The backup role is account-level, while copy permissions and the plan are
regional. Because each source plan references the destination KMS key, use the
following order (or create the role earlier in a shared IAM stack):

1. Backup account: create the locked vault, CMK, vault policy and key policy.
2. PROD primary region, stage 1: create the account-level role, local vault and
   CMK with `create_backup_plan = false`.
3. PROD secondary region: reuse the role, then create its vault, CMK and plan.
4. PROD primary region, stage 2: enable its plan and copy actions using the
   secondary region key ARN.
5. Verify backup and copy jobs, then run a restore test.
6. Optionally enable Vault Lock on PROD vaults after the restore test.

## Main inputs

| Input | Purpose |
| --- | --- |
| `name_prefix` | Prefix for plan, role and default vault names. |
| `backup_rules` | Frequency, windows, retention, cold storage and copy actions. |
| `selection_tags` | Tag conditions; defaults to `ToBackup=true` and `Owner=owner@eulerhermes.com`. |
| `owner_tag_value` | Owner tag value used by the default selection. |
| `selection_resources` / `selection_not_resources` | Optional explicit ARN includes/excludes. |
| `create_kms_key` / `kms_key_arn` | Create a rotating CMK or use an existing one. |
| `create_backup_plan` | Set `false` for a vault that only receives copies. |
| `create_iam_role` / `iam_role_name` / `iam_role_arn` | Create the role or reuse the account-level role across regions. |
| `cross_account_copy_sources` | Source role ARNs allowed to copy into this vault (destination account). |
| `vault_lock` | Lock retention range; include `changeable_for_days` for compliance (WORM), omit for governance. |

## Outputs

`vault_name`, `vault_arn`, `kms_key_arn`, `backup_plan_id`, `backup_plan_arn`,
`backup_role_arn`, `backup_role_name`, `selection_id`.

## Operational notes

- Tag selection covers AWS Backup-supported resources only; unsupported or
  untagged resources can be added with `selection_resources`.
- Cross-Region/account copies are full copies on the first run, then incremental
  where the resource type supports it.
- Monitor backup/copy job failures with CloudWatch/EventBridge and run periodic
  restore tests. A backup that has never been restored is not a validated backup.
