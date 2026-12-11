# RailShack fresh PITR lifecycle correction

This patch targets the uploaded repository snapshot. It intentionally uses a **new Foundation-managed PostgreSQL backup bucket**; it does not depend on the previous `railshack-pgbackrest-*` bucket.

## What changed

- Foundation passes its newly-created PostgreSQL backup bucket and platform KMS key to the EKS module.
- pgBackRest IRSA permissions now include S3 access to `railshack/*` and KMS data-key/encryption permissions for the Foundation key.
- Foundation exports the backup KMS key and DR bucket outputs.
- Workloads no longer default to the old bucket; the bucket and role ARN are required inputs.
- PostgreSQL Helm chart defaults no longer contain account-specific bucket names or role ARNs.
- S3 replication now selects all object prefixes, so `/railshack`, `postgres/`, and `lifecycle/` objects are included. Objects are encrypted by the source bucket's SSE-KMS default; scripts no longer force SSE-S3.
- Isolated PITR restore requires an application assertion and verifies PostgreSQL is promoted before it passes.
- Rebuild obtains the bucket name and IRSA role from Foundation outputs.

## Important: bootstrap the Terraform backend first

The uploaded repository's backend error is for the **Terraform state bucket**, not the PostgreSQL backup bucket. On a fresh account, create the backend once using local state:

```bash
cd enterprise-infrastructure/bootstrap/state-backend
terraform init
terraform plan -out=state-backend.tfplan
terraform apply state-backend.tfplan
terraform output -raw state_bucket_name
```

Use the resulting bucket name as GitHub repository variable `TF_STATE_BUCKET`. Do not commit the generated `terraform.tfstate`, plan, or `terraform.tfvars` containing secrets. Keep a secure backup of the bootstrap local state before moving it to any remote backend.

Then initialize Foundation and Workloads using the created bucket. Foundation must be applied before Workloads because Workloads needs these Foundation outputs:

```bash
terraform -chdir=enterprise-infrastructure/stacks/foundation init   -backend-config="bucket=$TF_STATE_BUCKET"   -backend-config="key=railshack/foundation/terraform.tfstate"   -backend-config="region=$AWS_REGION" -backend-config="encrypt=true" -backend-config="use_lockfile=true"

terraform -chdir=enterprise-infrastructure/stacks/foundation plan -out=foundation.tfplan
```

Review the plan before applying. After Foundation is created, set these values for Workloads from Foundation outputs (or export as `TF_VAR_...`):

```bash
export TF_VAR_pgbackrest_bucket_name="$(terraform -chdir=enterprise-infrastructure/stacks/foundation output -raw postgres_backup_bucket_name)"
export TF_VAR_pgbackrest_role_arn="$(terraform -chdir=enterprise-infrastructure/stacks/foundation output -raw pgbackrest_role_arn)"
```

## Required validations

1. `terraform fmt -check -recursive enterprise-infrastructure` (or run fmt per stack/module).
2. `terraform validate` for `bootstrap/state-backend`, `stacks/foundation`, and `stacks/workloads` after backend initialization and variables are supplied.
3. `helm lint enterprise-infrastructure/charts/postgresql` and render with the generated bucket and role ARN.
4. `bash -n` all lifecycle scripts.
5. Run the read-only/static acceptance checks.
6. Run live full backup, WAL advancement, isolated PITR restore with a meaningful `RESTORE_VALIDATION_SQL`.
7. Only after successful restore and a separately reviewed plan, test destroy/rebuild on disposable resources. The patch does not run apply or destroy.

## Security note

The uploaded archive included local `terraform.tfvars` files. This patch archive excludes all secret-bearing tfvars, state files, plans, provider caches, and generated credentials. Rotate any credentials that were present in the uploaded archive if they were real.

## Scope / limitations

This is a source correction package, not evidence of a successful AWS deployment. No AWS apply, backup, restore, EKS destroy, or rebuild was executed while preparing it. DR replication of SSE-KMS objects also depends on the configured S3 replication role and destination KMS key policy; verify the AWS replication status after the first object is uploaded.
