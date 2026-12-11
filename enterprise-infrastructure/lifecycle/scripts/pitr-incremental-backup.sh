#!/usr/bin/env bash
set -Eeuo pipefail
set +x
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; source "$HERE/pitr-common.sh"
require kubectl
TYPE="${BACKUP_TYPE:-diff}"
case "$TYPE" in full|diff|incr) ;; *) echo 'BACKUP_TYPE must be full, diff or incr' >&2; exit 2;; esac
wait_pg
if ! pg_exec pgbackrest --stanza="$POSTGRES_STANZA" info >/dev/null 2>&1; then
  pg_exec pgbackrest --stanza="$POSTGRES_STANZA" stanza-create
  TYPE=full
fi
pg_exec pgbackrest --stanza="$POSTGRES_STANZA" --type="$TYPE" backup
pg_exec pgbackrest --stanza="$POSTGRES_STANZA" check
pg_exec pgbackrest --stanza="$POSTGRES_STANZA" info
