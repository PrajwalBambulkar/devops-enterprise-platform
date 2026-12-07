#!/usr/bin/env bash
set -Eeuo pipefail
set +x
: "${AWS_REGION:?AWS_REGION is required}"
: "${POSTGRES_BACKUP_BUCKET:?POSTGRES_BACKUP_BUCKET is required}"
NAMESPACE="${POSTGRES_NAMESPACE:-data}"
STATEFULSET="${POSTGRES_STATEFULSET:-postgresql}"
PVC="${POSTGRES_PVC_NAME:-postgresql-data-postgresql-0}"
kubectl get pvc "$PVC" -n "$NAMESPACE" >/dev/null
PV="$(kubectl get pvc "$PVC" -n "$NAMESPACE" -o jsonpath='{.spec.volumeName}')"
if [[ -z "$PV" ]]; then echo "PVC is not bound to a PV" >&2; exit 1; fi
VOLUME_ID="$(kubectl get pv "$PV" -o jsonpath='{.spec.csi.volumeHandle}')"
if [[ -z "$VOLUME_ID" ]]; then echo "PV is not backed by an EBS CSI volume" >&2; exit 1; fi
STORAGE_SIZE="$(kubectl get pv "$PV" -o jsonpath='{.spec.capacity.storage}')"
echo "Scaling PostgreSQL down gracefully before cluster deletion..."
kubectl scale statefulset "$STATEFULSET" -n "$NAMESPACE" --replicas=0
kubectl wait --for=delete pod -l app.kubernetes.io/name=postgresql -n "$NAMESPACE" --timeout=600s
aws ec2 wait volume-available --volume-ids "$VOLUME_ID" --region "$AWS_REGION"
VOLUME_JSON="$(aws ec2 describe-volumes --volume-ids "$VOLUME_ID" --region "$AWS_REGION" --output json)"
AZ="$(jq -r '.Volumes[0].AvailabilityZone' <<< "$VOLUME_JSON")"
SIZE_GIB="$(jq -r '.Volumes[0].Size' <<< "$VOLUME_JSON")"
VOLUME_TYPE="$(jq -r '.Volumes[0].VolumeType' <<< "$VOLUME_JSON")"
SNAPSHOT_ID="$(aws ec2 create-snapshot --volume-id "$VOLUME_ID" --description "RailShack PostgreSQL weekend recovery $(date -u +%FT%TZ)" --tag-specifications "ResourceType=snapshot,Tags=[{Key=Name,Value=railshack-postgresql-weekend},{Key=Project,Value=railshack},{Key=ManagedBy,Value=weekend-lifecycle}]" --region "$AWS_REGION" --query SnapshotId --output text)"
echo "Waiting for EBS snapshot ${SNAPSHOT_ID}..."
aws ec2 wait snapshot-completed --snapshot-ids "$SNAPSHOT_ID" --region "$AWS_REGION"
BACKUP_URI="$(cat /tmp/railshack-latest-postgres-backup-uri)"
jq -n    --arg volume_id "$VOLUME_ID"    --arg availability_zone "$AZ"    --arg storage_size "$STORAGE_SIZE"    --argjson size_gib "$SIZE_GIB"    --arg volume_type "$VOLUME_TYPE"    --arg snapshot_id "$SNAPSHOT_ID"    --arg backup_uri "$BACKUP_URI"    --arg captured_at "$(date -u +%FT%TZ)"    '{volume_id:$volume_id,availability_zone:$availability_zone,storage_size:$storage_size,size_gib:$size_gib,volume_type:$volume_type,snapshot_id:$snapshot_id,backup_uri:$backup_uri,captured_at:$captured_at}'    > /tmp/railshack-postgres-volume.json
aws s3 cp /tmp/railshack-postgres-volume.json "s3://${POSTGRES_BACKUP_BUCKET}/lifecycle/postgres-volume.json" --region "$AWS_REGION" --sse AES256 --content-type application/json
echo "EBS metadata and completed snapshot saved to S3."
