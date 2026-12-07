#!/usr/bin/env bash
set -Eeuo pipefail
set +x
NAMESPACE="${POSTGRES_NAMESPACE:-data}"
POD="$(kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=postgresql -o jsonpath='{.items[0].metadata.name}')"
[[ -n "$POD" ]] || { echo "PostgreSQL pod not found" >&2; exit 1; }
PASSWORD="$(kubectl get secret postgresql-auth -n "$NAMESPACE" -o jsonpath='{.data.postgres-password}' | base64 -d)"
kubectl exec -n "$NAMESPACE" "$POD" -- env PGPASSWORD="$PASSWORD" pg_isready -U postgres
kubectl exec -n "$NAMESPACE" "$POD" -- env PGPASSWORD="$PASSWORD" psql -U postgres -d postgres -Atc 'SELECT datname FROM pg_database WHERE datistemplate = false ORDER BY datname;'
echo "PostgreSQL is ready. Review the database list above for expected databases."
