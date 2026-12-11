#!/usr/bin/env bash
set -Eeuo pipefail
set +x
: "${AWS_REGION:=us-east-1}"
: "${POSTGRES_NAMESPACE:=data}"
: "${POSTGRES_POD:=postgresql-0}"
: "${POSTGRES_STANZA:=railshack}"
: "${POSTGRES_CONTAINER:=postgresql}"
require() { command -v "$1" >/dev/null 2>&1 || { echo "Missing required command: $1" >&2; exit 2; }; }
pg_exec() { kubectl exec -n "$POSTGRES_NAMESPACE" "$POSTGRES_POD" -c "$POSTGRES_CONTAINER" -- "$@"; }
wait_pg() { kubectl wait -n "$POSTGRES_NAMESPACE" --for=condition=Ready "pod/$POSTGRES_POD" --timeout="${POD_TIMEOUT:-600s}"; }
