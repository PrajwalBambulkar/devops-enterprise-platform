#!/usr/bin/env bash
set -Eeuo pipefail
set +x
: "${AWS_REGION:?AWS_REGION is required}"
: "${POSTGRES_BACKUP_BUCKET:?POSTGRES_BACKUP_BUCKET is required}"
META=/tmp/railshack-postgres-volume.json
aws s3 cp "s3://${POSTGRES_BACKUP_BUCKET}/lifecycle/postgres-volume.json" "$META" --region "$AWS_REGION"
VOLUME_ID="$(jq -r '.volume_id' "$META")"
SNAPSHOT_ID="$(jq -r '.snapshot_id' "$META")"
AZ="$(jq -r '.availability_zone' "$META")"
SIZE="$(jq -r '.size_gib' "$META")"
if aws ec2 describe-volumes --volume-ids "$VOLUME_ID" --region "$AWS_REGION" >/dev/null 2>&1; then
  STATUS="$(aws ec2 describe-volumes --volume-ids "$VOLUME_ID" --region "$AWS_REGION" --query 'Volumes[0].State' --output text)"
  if [[ "$STATUS" == "deleted" ]]; then echo "Recorded EBS volume is deleted" >&2; exit 1; fi
  echo "Reusing retained EBS volume ${VOLUME_ID} (${STATUS}); waiting for detach if required"
  aws ec2 wait volume-available --volume-ids "$VOLUME_ID" --region "$AWS_REGION"
else
  echo "Original EBS volume missing; recreating from completed snapshot ${SNAPSHOT_ID} in ${AZ}"
  NEW_VOLUME_ID="$(aws ec2 create-volume --snapshot-id "$SNAPSHOT_ID" --availability-zone "$AZ" --volume-type gp3 --size "$SIZE" --encrypted --tag-specifications 'ResourceType=volume,Tags=[{Key=Name,Value=railshack-postgresql-data},{Key=Project,Value=railshack},{Key=ManagedBy,Value=weekend-lifecycle}]' --region "$AWS_REGION" --query VolumeId --output text)"
  aws ec2 wait volume-available --volume-ids "$NEW_VOLUME_ID" --region "$AWS_REGION"
  jq --arg id "$NEW_VOLUME_ID" '.volume_id=$id' "$META" > "${META}.new"
  mv "${META}.new" "$META"
  aws s3 cp "$META" "s3://${POSTGRES_BACKUP_BUCKET}/lifecycle/postgres-volume.json" --region "$AWS_REGION" --content-type application/json
  VOLUME_ID="$NEW_VOLUME_ID"
fi
STATUS="$(aws ec2 describe-volumes --volume-ids "$VOLUME_ID" --region "$AWS_REGION" --query 'Volumes[0].State' --output text)"
if [[ "$STATUS" != "available" ]]; then echo "EBS volume is not available: ${STATUS}" >&2; exit 1; fi
echo "::notice::POSTGRES_EBS_VOLUME_ID=${VOLUME_ID}"
if [[ -n "${GITHUB_ENV:-}" ]]; then
  {
    echo "POSTGRES_EBS_VOLUME_ID=${VOLUME_ID}"
    echo "POSTGRES_EBS_VOLUME_AZ=${AZ}"
    echo "POSTGRES_STORAGE_SIZE=${SIZE}Gi"
  } >> "$GITHUB_ENV"
else
  echo "POSTGRES_EBS_VOLUME_ID=${VOLUME_ID}"
  echo "POSTGRES_EBS_VOLUME_AZ=${AZ}"
  echo "POSTGRES_STORAGE_SIZE=${SIZE}Gi"
fi
