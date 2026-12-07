#!/usr/bin/env bash
set -Eeuo pipefail
set +x
: "${AWS_REGION:?AWS_REGION is required}"
: "${POSTGRES_BACKUP_BUCKET:?POSTGRES_BACKUP_BUCKET is required}"
: "${BACKUP_URI:?BACKUP_URI is required; pass the exact backup URI from lifecycle metadata}"
NAMESPACE="${POSTGRES_NAMESPACE:-data}"
POD="$(kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=postgresql -o jsonpath='{.items[0].metadata.name}')"
PASSWORD="$(kubectl get secret postgresql-auth -n "$NAMESPACE" -o jsonpath='{.data.postgres-password}' | base64 -d)"
echo "Restoring logical backup ${BACKUP_URI} into PostgreSQL. This operation can overwrite existing databases."
aws s3 cp "$BACKUP_URI" - --region "$AWS_REGION" | gzip -dc | kubectl exec -i -n "$NAMESPACE" "$POD" -- env PGPASSWORD="$PASSWORD" psql -U postgres -d postgres
