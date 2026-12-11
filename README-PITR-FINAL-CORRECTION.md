# RailShack fresh-deployment PITR correction

## What this overlay changes
- Foundation owns exactly one primary PostgreSQL backup bucket and one DR replica bucket.
- EKS pgBackRest IRSA is granted access to the Foundation bucket and its KMS key.
- Workloads require bucket and role ARNs as explicit Foundation outputs; no stale bucket or account-specific role defaults remain.
- S3 replication covers all prefixes (`railshack/`, `postgres/`, and `lifecycle/`) and selects SSE-KMS objects.
- Logical backup and EBS metadata uploads do not override the bucket's SSE-KMS default with SSE-S3.
- The restore test requires application SQL validation and confirms PostgreSQL is promoted; its test PVC uses a Delete-policy StorageClass.
- Monday rebuild reuses or recreates the retained EBS volume from the snapshot and passes Foundation outputs to Workloads.
- Foundation has an active S3 backend declaration; the bootstrap helper creates the backend first.
- The old persistent-backup stack is explicitly deprecated to prevent a second bucket.

## Deployment order
1. Review `enterprise-infrastructure/bootstrap/state-backend/` and run `bash enterprise-infrastructure/bootstrap/bootstrap-state-backend.sh` from repository root. Review its plan and type `CREATE_STATE_BACKEND` only after confirming the account/region. The helper prints `TF_STATE_BUCKET`, `AWS_REGION`, and `TF_STATE_KMS_KEY_ARN`.
2. Set GitHub environment/repository variables `TF_STATE_BUCKET`, `TF_STATE_KMS_KEY_ARN`, `AWS_REGION`, `TF_APPLY_ROLE_ARN`, `PGRESTORE_TEST_IMAGE`, and `PITR_TARGET_TIME_UTC`. Set secrets `POSTGRES_PASSWORD`, `AUTH_SECRET`, `GRAFANA_ADMIN_PASSWORD`, and the quiesce confirmation. Set `RESTORE_VALIDATION_SQL` to a real application data assertion.
3. Copy `backend.hcl.example` to a local untracked `backend.hcl`, replace the bucket and KMS placeholders with bootstrap outputs, then run `terraform -chdir=enterprise-infrastructure/stacks/foundation init -reconfigure -backend-config=backend.hcl`. Do the same for Workloads with its own key. Never commit the populated backend files. Do not apply before reviewing `terraform plan`.
4. Apply Foundation. It creates VPC, KMS, primary/DR buckets, replication, IAM and EKS.
5. Read Foundation outputs and pass these to Workloads: `eks_cluster_name`, `alb_controller_role_arn`, `pgbackrest_role_arn`, `postgres_backup_bucket_name`. Also pass secrets as `TF_VAR_*`.
6. Run Workloads plan, review, then apply. Build/push the PostgreSQL pgBackRest image before the Helm release pulls it.
7. Run the acceptance runner. Then run a full backup, force WAL switch, verify new WAL reaches S3, and perform isolated PITR restore with meaningful `RESTORE_VALIDATION_SQL`.
8. The root `.github/workflows/postgres-daily-backup.yml` is the active daily schedule; nested `.github` files are not active GitHub workflows. Keep `ENABLE_PITR_LIFECYCLE` disabled until a complete restore drill and manual approval. Never use a schedule as the first destroy test.

## Important limitations
- This is a source correction overlay, not a live AWS deployment.
- Terraform/Helm validation and AWS backup/restore were not executed in this packaging environment.
- The archive deliberately excludes real `terraform.tfvars`, state files, credentials, and `.terraform` directories. The source archive previously shared in this conversation included live-looking application/Grafana/PostgreSQL secrets in `stacks/workloads/terraform.tfvars`; rotate those values and remove that file from Git history if it was committed. Add `*.tfvars` and populated `backend.hcl` files to `.gitignore` (keep only `*.tfvars.example`).
- EBS volume/snapshot recovery is same-AZ for the existing volume; cross-AZ recovery requires snapshot copy and new AZ selection, not just volume recreation.
