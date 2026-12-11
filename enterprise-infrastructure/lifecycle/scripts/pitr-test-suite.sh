#!/usr/bin/env bash
set -Eeuo pipefail
set +x
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"
command -v bash >/dev/null
command -v terraform >/dev/null
command -v helm >/dev/null
command -v kubectl >/dev/null
bash -n lifecycle/scripts/*.sh
terraform -chdir=modules/eks fmt -check -recursive
terraform -chdir=modules/eks validate
terraform -chdir=stacks/foundation fmt -check -recursive
terraform -chdir=stacks/foundation validate
terraform -chdir=stacks/workloads fmt -check -recursive
terraform -chdir=stacks/workloads validate
helm lint charts/postgresql --set-string postgresPassword=validation-only-not-a-secret
helm template railshack-postgresql charts/postgresql --namespace data --set-string postgresPassword=validation-only-not-a-secret >/tmp/railshack-postgresql-rendered.yaml
grep -q 'archive_command' /tmp/railshack-postgresql-rendered.yaml
grep -q 'pgbackrest-config' /tmp/railshack-postgresql-rendered.yaml
echo 'Static validation passed. This does not prove AWS IAM, S3 WAL upload, or PITR restore. Run live backup/restore tests separately.'
