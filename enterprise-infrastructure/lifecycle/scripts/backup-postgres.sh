#!/usr/bin/env bash
set -Eeuo pipefail
set +x
: "${AWS_REGION:?AWS_REGION is required}"
: "${POSTGRES_BACKUP_BUCKET:?POSTGRES_BACKUP_BUCKET is required}"
NAMESPACE="${POSTGRES_NAMESPACE:-data}"
LABEL="${POSTGRES_POD_SELECTOR:-app.kubernetes.io/name=postgresql}"
POD="$(kubectl get pods -n "$NAMESPACE" -l "$LABEL" -o jsonpath='{.items[0].metadata.name}')"
if [[ -z "$POD" ]]; then echo "PostgreSQL pod not found" >&2; exit 1; fi
PASSWORD="$(kubectl get secret postgresql-auth -n "$NAMESPACE" -o jsonpath='{.data.postgres-password}' | base64 -d)"
if [[ -z "$PASSWORD" ]]; then echo "PostgreSQL password secret is empty" >&2; exit 1; fi
KEY="postgres/daily/$(date -u +%Y%m%dT%H%M%SZ).sql.gz"
echo "Creating PostgreSQL logical backup: s3://${POSTGRES_BACKUP_BUCKET}/${KEY}"
kubectl exec -n "$NAMESPACE" "$POD" -- env PGPASSWORD="$PASSWORD" pg_dumpall -U postgres --clean --if-exists    | gzip -1    | aws s3 cp - "s3://${POSTGRES_BACKUP_BUCKET}/${KEY}" --region "$AWS_REGION" --sse AES256 --content-type application/gzip
echo "s3://${POSTGRES_BACKUP_BUCKET}/${KEY}" > /tmp/railshack-latest-postgres-backup-uri
