# RailShack weekend lifecycle (Option B)

## Selected design

- Friday 18:30 UTC (Saturday 00:00 Asia/Kolkata): pause Argo CD reconciliation, delete Ingress/LoadBalancer resources and verify controller-managed ALB/NLB cleanup, create the logical PostgreSQL backup, gracefully scale PostgreSQL down, create an EBS snapshot, save EBS volume metadata to S3, destroy the Kubernetes workloads stack, then set `enable_eks=false` in the foundation stack. VPC, subnets, NAT, Terraform state bucket, PostgreSQL backup bucket, EBS volume, and EBS snapshot remain.
- Monday 02:30 UTC (08:00 Asia/Kolkata): set `enable_eks=true`, recreate EKS in the same VPC/AZs, wait for the managed node group and EBS CSI add-on, reuse the retained EBS volume (or recreate it from the completed snapshot), create a static PV pinned to the original AZ, reinstall workloads, and verify PostgreSQL.
- Weekday logical PostgreSQL backups run at 23:30 Asia/Kolkata (Monday-Friday) while the cluster is available.

## Why the data survives

1. PostgreSQL is a StatefulSet with `persistentVolumeClaimRetentionPolicy.whenDeleted=Retain` and `whenScaled=Retain`.
2. Its gp3 EBS StorageClass uses reclaim policy `Retain` and encrypted volumes.
3. Before EKS deletion, the workflow records the EBS volume ID, original AZ, size, completed snapshot ID, and S3 logical backup URI in the durable backup bucket.
4. Monday startup creates a static CSI PV referencing the existing EBS volume and binds it to `postgresql-data-postgresql-0`.
5. If the original EBS volume is missing, startup creates a replacement volume from the snapshot in the original AZ.
6. A compressed `pg_dumpall` backup is stored in S3 as an independent recovery path.

**Important limitations:** EBS volumes are AZ-bound. The VPC and private subnets must preserve the original AZ. Do not change the AZ list or delete the VPC while retained database volumes exist. EBS snapshots and S3 backups incur charges. The workflow stops on any failed backup, snapshot, or workload teardown step and will not continue to EKS deletion.

## GitHub repository configuration

Create GitHub repository variables:

- `AWS_REGION=us-east-1`
- `TF_STATE_BUCKET=<actual bootstrap output state_bucket_name>`
- `POSTGRES_BACKUP_BUCKET=<foundation output postgres_backup_bucket_name>` (used by daily backup workflow; shutdown/startup also read it from Terraform output)
- `EKS_CLUSTER_NAME=railshack-primary-eks` (optional; default is the configured project cluster name)
- `GITOPS_REPO_URL=<actual enterprise-gitops Git URL>`
- `GITOPS_REVISION=main` (optional)
- `GITOPS_SERVICES_PATH=services/*` (optional; each directory must contain a deployable Helm chart)
- `TF_APPLY_ROLE_ARN=<foundation output terraform_apply_role_arn>`
- `ENABLE_WEEKEND_LIFECYCLE=false` initially; set to `true` only after all prerequisites are validated.

Create GitHub Actions secrets:

- `POSTGRES_PASSWORD`
- `REDIS_PASSWORD`
- `GRAFANA_ADMIN_PASSWORD`

Configure the GitHub Environment `aws-production` and its deployment protection reviewers if approval is required. The AWS role trust policy must allow this environment subject. The role must have the permissions in `policies/terraform-lifecycle-apply-policy.json`, adjusted to the actual state bucket name and account. This policy is a review template, not automatically attached. It includes project-scoped intent but some EC2/IAM actions use `Resource: *` because AWS APIs require it; review and tighten conditions before attaching. Do not attach AdministratorAccess.

## First-time prerequisites

1. Bootstrap the Terraform state bucket manually after reviewing its plan.
2. Apply foundation with `enable_eks=true` only after explicit approval.
3. Record the state bucket and PostgreSQL backup bucket names as GitHub variables.
4. Create/review the AWS apply role policy and GitHub environment protection.
5. Initialize/apply workloads with strong GitHub secrets and the `alb_controller_role_arn` foundation output.
6. Confirm the PostgreSQL PVC is Bound, run `lifecycle/scripts/backup-postgres.sh`, and verify the S3 object exists.
7. Run the Monday startup workflow manually once and validate data recovery before enabling scheduled deletion.
8. Set `ENABLE_WEEKEND_LIFECYCLE=true` only after the manual end-to-end test passes.

## Manual controls

- Shutdown: Actions → RailShack Weekend Shutdown → Run workflow → enter `DELETE_EKS`.
- Startup: Actions → RailShack Monday Startup → Run workflow → enter `START_EKS`.
- Restore logical backup: set `BACKUP_URI` to the exact S3 backup URI and run `lifecycle/scripts/restore-postgres-from-s3.sh`. This overwrites/recreates database objects and must be performed only after a separate backup and explicit approval.

## Failure safety

- Backup or snapshot failure: workflow exits before workloads or EKS are destroyed.
- Workloads Terraform destroy failure: workflow exits before EKS deletion.
- EKS recreation failure: workloads are not deployed; the EBS volume and S3 backups remain.
- Volume missing: startup recreates it from the snapshot in the recorded AZ.
- PostgreSQL readiness/data check failure: workflow fails and leaves the S3 logical backup and EBS snapshot intact for manual recovery.

## Cost note

Option B removes EKS control-plane and node-group charges for the weekend. The VPC, NAT Gateway, backup bucket, EBS volume, EBS snapshot, and retained network resources continue to incur charges. If cost reduction is the priority, NAT Gateway is the main remaining fixed networking cost; disabling it requires a separate private egress design and must not be done by the lifecycle workflow.
