#!/usr/bin/env bash
set -Eeuo pipefail
set +x

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/pitr-common.sh"

require kubectl
wait_pg

WAIT_SECONDS="${WAL_ARCHIVE_WAIT_SECONDS:-240}"
POLL_SECONDS="${WAL_ARCHIVE_POLL_SECONDS:-5}"

echo "===== CHECK POSTGRESQL PRIMARY ====="

RECOVERY_STATE="$(
  pg_exec psql -X -U postgres -d postgres -Atc \
    'SELECT pg_is_in_recovery();' | tr -d '\r'
)"

if [[ "$RECOVERY_STATE" != "f" ]]; then
  echo "ERROR: PostgreSQL is in recovery or is not the writable primary." >&2
  exit 1
fi

echo "PostgreSQL is primary."

echo "===== CAPTURE PREVIOUS WAL ====="

PREVIOUS_WAL="$(
  pg_exec psql -X -U postgres -d postgres -Atc \
    "SELECT COALESCE(last_archived_wal, '') FROM pg_stat_archiver;" |
    tr -d '\r'
)"

echo "Previously archived WAL: ${PREVIOUS_WAL:-NONE}"

echo "===== FORCE WAL SWITCH ====="

pg_exec psql -X -U postgres -d postgres -v ON_ERROR_STOP=1 \
  -c 'SELECT pg_switch_wal();'

echo "===== WAIT FOR NEW WAL ARCHIVAL ====="

ELAPSED=0
CURRENT_WAL=""

while (( ELAPSED < WAIT_SECONDS )); do
  CURRENT_WAL="$(
    pg_exec psql -X -U postgres -d postgres -Atc \
      "SELECT COALESCE(last_archived_wal, '') FROM pg_stat_archiver;" |
      tr -d '\r'
  )"

  if [[ -n "$CURRENT_WAL" && "$CURRENT_WAL" != "$PREVIOUS_WAL" ]]; then
    echo "New WAL archived: $CURRENT_WAL"
    break
  fi

  sleep "$POLL_SECONDS"
  ELAPSED=$((ELAPSED + POLL_SECONDS))
done

if [[ -z "$CURRENT_WAL" || "$CURRENT_WAL" == "$PREVIOUS_WAL" ]]; then
  echo "ERROR: No new WAL was archived within ${WAIT_SECONDS} seconds." >&2
  exit 1
fi

echo "===== CHECK ARCHIVER ERRORS ====="

LATEST_FAILURE="$(
  pg_exec psql -X -U postgres -d postgres -Atc \
    "SELECT CASE
       WHEN last_failed_time IS NOT NULL
        AND (last_archived_time IS NULL
             OR last_failed_time > last_archived_time)
       THEN 1 ELSE 0
     END
     FROM pg_stat_archiver;" | tr -d '\r'
)"

if [[ "$LATEST_FAILURE" != "0" ]]; then
  echo "ERROR: Latest WAL archive attempt failed after the last successful archive." >&2
  exit 1
fi

echo "===== VERIFY PGBACKREST ====="

pg_exec pgbackrest --stanza="$POSTGRES_STANZA" check
pg_exec pgbackrest --stanza="$POSTGRES_STANZA" info

echo "SUCCESS: PostgreSQL primary, new WAL archival and pgBackRest checks passed."
