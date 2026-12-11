#!/usr/bin/env bash
set -Eeuo pipefail
set +x
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; source "$HERE/pitr-common.sh"
require kubectl
wait_pg
# Bootstrap the stanza on first deployment/repository creation; preserve it on later runs.
if [[ "${CREATE_STANZA:-false}" == "true" ]] || ! pg_exec pgbackrest --stanza="$POSTGRES_STANZA" info >/dev/null 2>&1; then
  pg_exec pgbackrest --stanza="$POSTGRES_STANZA" stanza-create
fi
pg_exec pgbackrest --stanza="$POSTGRES_STANZA" --type=full backup
pg_exec pgbackrest --stanza="$POSTGRES_STANZA" check
pg_exec pgbackrest --stanza="$POSTGRES_STANZA" info
