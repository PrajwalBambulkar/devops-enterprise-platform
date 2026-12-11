#!/usr/bin/env bash
set -Eeuo pipefail
set +x
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
: "${CONFIRM_QUIESCE:?Set CONFIRM_QUIESCE=YES only after all application writers, queues and cronjobs are stopped}"
[[ "$CONFIRM_QUIESCE" == YES ]] || { echo 'Quiesce confirmation mismatch' >&2; exit 2; }
: "${PITR_TARGET_TIME:?Set PITR_TARGET_TIME to a UTC recovery target}"
: "${POSTGRES_BACKUP_BUCKET:?Set POSTGRES_BACKUP_BUCKET}"
: "${PGRESTORE_TEST_IMAGE:?Set PGRESTORE_TEST_IMAGE}"
: "${PGRESTORE_TEST_ROLE_ARN:?Set PGRESTORE_TEST_ROLE_ARN}"
: "${RESTORE_VALIDATION_SQL:?Set SQL that verifies a known application record/count in the restored database}"
# First deployment: create the stanza if missing and take a full backup before checking WAL.
"$ROOT/lifecycle/scripts/pitr-full-backup.sh"
NAMESPACE="${POSTGRES_NAMESPACE:-data}"
POD="${POSTGRES_POD:-postgresql-0}"
CONTAINER="${POSTGRES_CONTAINER:-postgresql}"
kubectl exec -n "$NAMESPACE" "$POD" -c "$CONTAINER" -- psql -X -U postgres -d postgres -v ON_ERROR_STOP=1 -c 'SELECT pg_switch_wal();'
# Require the archive queue to drain before declaring the restore point safe.
for _ in $(seq 1 120); do
  PENDING="$(kubectl exec -n "$NAMESPACE" "$POD" -c "$CONTAINER" -- psql -X -U postgres -d postgres -Atc "SELECT count(*) FROM pg_ls_archive_statusdir() WHERE name LIKE '%.ready';" | tr -d '\r')"
  [[ "$PENDING" == 0 ]] && break
  sleep 5
done
[[ "${PENDING:-1}" == 0 ]] || { echo 'WAL archive queue did not drain; destroy blocked' >&2; exit 1; }
"$ROOT/lifecycle/scripts/pitr-verify-wal.sh"
# PITR restore must prove promotion and application data before any deletion.
"$ROOT/lifecycle/scripts/pitr-restore-test.sh"
# Independent logical dump plus a completed EBS snapshot are required before teardown.
"$ROOT/lifecycle/scripts/backup-postgres.sh"
"$ROOT/lifecycle/scripts/capture-ebs-volume.sh"
[[ "${CONFIRM_DESTROY:-}" == DESTROY_DISPOSABLE_EKS ]] || { echo 'Restore passed. To destroy only disposable workloads/EKS, rerun with CONFIRM_DESTROY=DESTROY_DISPOSABLE_EKS' >&2; exit 3; }
# Never destroys foundation/VPC/S3/state-backend. Workloads then EKS only.
terraform -chdir="$ROOT/stacks/workloads" destroy -input=false -auto-approve
terraform -chdir="$ROOT/stacks/foundation" apply -input=false -auto-approve -var='enable_eks=false'
echo 'Disposable workloads/EKS removed. Persistent foundation, S3 backups and Terraform state were not targeted.'
