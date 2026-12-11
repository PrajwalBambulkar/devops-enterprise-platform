# RailShack PostgreSQL PITR lifecycle implementation

## What this package changes

- Foundation creates and owns the primary SSE-KMS PostgreSQL repository bucket and cross-region replica. Workloads consume Foundation outputs; the persistent-backup stack is deprecated.
- Parameterizes the EKS pgBackRest IRSA policy with the repository bucket name and wires the bucket/role into the PostgreSQL Helm release.
- Removes `restore_command` from the normal primary PostgreSQL server. Recovery commands belong only in recovery mode.
- Adds guarded full/differential/incremental backup, WAL verification, isolated restore, safe teardown and rebuild scripts.
- Places scheduled workflows in the actual repository-root `.github/workflows` directory.

## Critical assumptions to verify before any apply

1. The existing bucket must still exist in account `865369795171`, region `us-east-1`, with versioning enabled. The package does not create, import, or delete it.
2. Check its default encryption before backup. If it uses SSE-KMS, add the exact KMS key ARN and narrowly scoped `kms:Decrypt`, `kms:Encrypt`, `kms:GenerateDataKey`, and `kms:DescribeKey` permissions to the pgBackRest role and key policy. The current generated IAM role is S3-only and assumes SSE-S3. Do not proceed with PITR backup until this is confirmed.
3. The pgBackRest image must actually contain a compatible pgBackRest binary. A registry manifest is not proof. Build/push the Dockerfile in this package, then verify with `docker run --rm IMAGE pgbackrest version`.
4. `repo1-s3-key-type=web-id` must be supported by the pgBackRest version in the image. Verify `pgbackrest help`/official documentation for that exact version before rollout.
5. The EKS cluster must have its IAM OIDC provider enabled and IRSA working. Verify the PostgreSQL pod receives `AWS_ROLE_ARN` and `AWS_WEB_IDENTITY_TOKEN_FILE` and can access only the expected bucket prefix.
6. The archive path is `/railshack`. Confirm the existing bucket has no incompatible pgBackRest repository already in that prefix before the first stanza-create.
7. The foundation stack still has a separate S3 bucket resource and lifecycle configuration. The pgBackRest role/chart use the verified existing bucket, not that foundation bucket. Do not confuse the two. Do not apply `persistent-backup` until `terraform plan` shows only a data source and no create/destroy actions.
8. This package does not migrate or rewrite Terraform state. Do not run `terraform destroy` on foundation/bootstrap. The supported lifecycle is deleting workloads and EKS only while retaining foundation, VPC, backup bucket, KMS, and remote state.

## Install

From the repository root, on branch `feature/railshack-pitr-lifecycle`:

```bash
bash /path/to/railshack-pitr-implementation/install.sh "$HOME/devops-enterprise-platform"
```

The installer only copies/updates files and applies deterministic source edits. It does **not** run Terraform, Helm, kubectl, AWS operations, or destroy anything.

## Required GitHub repository configuration

GitHub Environment: `aws-production` (protect it with required reviewers before enabling the lifecycle).

Repository/Environment Variables:

- `ENABLE_PITR_LIFECYCLE` = `false` initially; change to `true` only after manual PITR tests pass.
- `TF_APPLY_ROLE_ARN` = approved GitHub OIDC Terraform role ARN.
- `TF_STATE_BUCKET` = existing remote Terraform state bucket.
- `AWS_REGION` = `us-east-1`.
- `POSTGRES_BACKUP_BUCKET` = Foundation output `postgres_backup_bucket_name`.
- `PGRESTORE_TEST_IMAGE` = verified custom PostgreSQL/pgBackRest image.
- `PGRESTORE_TEST_ROLE_ARN` = pgBackRest IRSA role ARN from foundation output.
- `PITR_TARGET_TIME_UTC` = explicit UTC restore target used by the isolated test.
- `RESTORE_VALIDATION_SQL` = SQL assertion that checks a known application row/count in the restored database; required for destroy authorization.

Environment Secrets:

- `POSTGRES_PASSWORD`, `AUTH_SECRET`, `GRAFANA_ADMIN_PASSWORD`.
- `CONFIRM_QUIESCE` = `YES` only after all app writers/queues/cronjobs are stopped.
- `CONFIRM_DESTROY` = `DESTROY_DISPOSABLE_EKS` only when authorizing teardown.

Do not store AWS access keys; use GitHub OIDC.

## Validation sequence (no destroy)

```bash
cd ~/devops-enterprise-platform/enterprise-infrastructure
terraform -chdir=stacks/persistent-backup init
terraform -chdir=stacks/persistent-backup plan
terraform -chdir=modules/eks fmt -check -recursive
terraform -chdir=modules/eks validate
terraform -chdir=stacks/foundation fmt -check -recursive
terraform -chdir=stacks/foundation validate
terraform -chdir=stacks/workloads fmt -check -recursive
terraform -chdir=stacks/workloads validate
helm lint charts/postgresql --set-string postgresPassword=validation-only
helm template railshack-postgresql charts/postgresql -n data --set-string postgresPassword=validation-only >/tmp/railshack-postgres-rendered.yaml
bash -n lifecycle/scripts/*.sh
```

`persistent-backup` plan must show **no bucket creation or deletion**. If the plan fails because the bucket is inaccessible, stop and fix access; do not replace it with a new bucket.

## First live bootstrap

After Terraform/Helm plan review and confirming bucket encryption/IRSA/image compatibility:

```bash
export AWS_REGION=us-east-1
export POSTGRES_BACKUP_BUCKET="$(terraform -chdir=stacks/foundation output -raw postgres_backup_bucket_name)"
export PGRESTORE_TEST_IMAGE='YOUR_VERIFIED_IMAGE:TAG'
export PGRESTORE_TEST_ROLE_ARN="$(terraform -chdir=stacks/foundation output -raw pgbackrest_role_arn)"
export POSTGRES_NAMESPACE=data
export POSTGRES_POD=postgresql-0
export CREATE_STANZA=true
bash lifecycle/scripts/pitr-full-backup.sh
unset CREATE_STANZA
BACKUP_TYPE=diff bash lifecycle/scripts/pitr-incremental-backup.sh
bash lifecycle/scripts/pitr-verify-wal.sh
```

Run a write-marker test in the application database before restore testing. Set `PITR_TARGET_TIME` to a UTC time after the marker was committed and after the corresponding WAL was archived:

```bash
export PITR_TARGET_TIME='2026-12-11T00:00:00Z' # replace with a real target
bash lifecycle/scripts/pitr-restore-test.sh
```

The restore test creates a new namespace and a new empty PVC; it does not mount production PGDATA. It deletes the namespace on exit unless `KEEP_PITR_TEST=true`. Add a meaningful `RESTORE_VALIDATION_SQL` for an application table/marker; a successful `pg_isready` alone is not enough for production acceptance.

## Manual safe teardown and rebuild

Only after the restore test and application-level integrity assertions pass:

```bash
# Stop all API workers, consumers, scheduled jobs and write-producing workloads first.
export CONFIRM_QUIESCE=YES
export CONFIRM_DESTROY=DESTROY_DISPOSABLE_EKS
bash lifecycle/scripts/safe-destroy.sh
```

The safe-destroy script deletes only the workloads stack and toggles EKS off in foundation. It deliberately does not run `terraform destroy` on foundation, bootstrap, or the backup repository. After rebuild:

```bash
export TF_STATE_BUCKET='YOUR_EXISTING_STATE_BUCKET'
export TF_VAR_postgres_password='...'
export TF_VAR_auth_secret='...'
export TF_VAR_grafana_admin_password='...'
bash lifecycle/scripts/rebuild-infrastructure.sh
```

The rebuild script does not automatically recover production PGDATA or enable app traffic. Recovery must be deliberately selected and validated. This prevents a fresh empty database from being mistaken for a restored database.

## Scheduling

- Friday 00:00 IST: `.github/workflows/weekend-shutdown.yml` (cron `30 18 * * 4` UTC).
- Monday 08:00 IST: `.github/workflows/monday-startup.yml` (cron `30 2 * * 1` UTC).

Keep `ENABLE_PITR_LIFECYCLE=false` until the complete manual cycle has passed. GitHub-hosted scheduled workflows can be delayed; do not use this design where exact start/stop minute guarantees are required.

## RPO/RTO statement

pgBackRest continuous WAL archiving is asynchronous. The recoverable point is the latest WAL successfully archived to S3, not necessarily the exact moment of a sudden infrastructure failure. The graceful shutdown flow forces a WAL switch and waits for pending archive files to clear, then runs a final backup and isolated restore test. This is not a strict zero-RPO guarantee.
