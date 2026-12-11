# RailShack PITR Client Acceptance Fixpack

This fixpack adds the PostgreSQL/pgBackRest Dockerfile that was present in the source archive but omitted from the earlier ZIP, plus a consolidated acceptance runner.

## Install
From the repository root:

```bash
unzip -o railshack-pitr-client-acceptance.zip -d .
chmod +x enterprise-infrastructure/lifecycle/scripts/pitr-client-acceptance.sh
```

## Run non-destructive acceptance checks

```bash
cd ~/devops-enterprise-platform
AWS_REGION=us-east-1 \
POSTGRES_BACKUP_BUCKET=railshack-pgbackrest-865369795171-f248ac5d \
bash enterprise-infrastructure/lifecycle/scripts/pitr-client-acceptance.sh
```

The runner checks Terraform, Helm, Docker image build, AWS identity, S3 bucket encryption/versioning, IRSA trust, EKS/Kubernetes and pgBackRest availability. Live full backup/WAL/isolated restore are skipped unless explicitly enabled.

## Run live backup + WAL + isolated restore

Only after confirming the target time and validation SQL:

```bash
export PGRESTORE_TEST_IMAGE='YOUR_PUSHED_IMAGE:TAG'
export PGRESTORE_TEST_ROLE_ARN='YOUR_PGBACKREST_IRSA_ROLE_ARN'
export PITR_TARGET_TIME='YYYY-MM-DDTHH:MM:SSZ'
export RESTORE_VALIDATION_SQL='SELECT 1; -- replace with a real RailShack table/row assertion'
export RUN_LIVE_PITR=YES
export CREATE_STANZA=false # true only for the first stanza creation
bash enterprise-infrastructure/lifecycle/scripts/pitr-client-acceptance.sh
```

The EKS nodes must be able to pull the specified image. The restore test creates a separate namespace and PVC. It does not destroy production resources.

**Never use this runner as proof that destroy/rebuild is tested.** It deliberately never runs `terraform destroy` or production teardown. Destroy/rebuild must be a separately approved change after restore and data validation pass.
