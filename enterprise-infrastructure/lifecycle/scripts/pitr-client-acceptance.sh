#!/usr/bin/env bash
# RailShack PITR client acceptance runner. Never destroys infrastructure.
set -Eeuo pipefail
set +x
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
REPO="$(cd "$ROOT/.." && pwd)"
LOG="${PITR_ACCEPTANCE_LOG:-$REPO/pitr-client-acceptance-$(date -u +%Y%m%dT%H%M%SZ).log}"
PASS=0; WARN=0; FAIL=0
exec > >(tee -a "$LOG") 2>&1
ok(){ PASS=$((PASS+1)); printf '\n[PASS] %s\n' "$*"; }
warn(){ WARN=$((WARN+1)); printf '\n[WARN] %s\n' "$*"; }
fail(){ FAIL=$((FAIL+1)); printf '\n[FAIL] %s\n' "$*"; }
need(){ command -v "$1" >/dev/null 2>&1 || { fail "Missing command: $1"; return 1; }; }
run(){ printf '\n$'; printf ' %q' "$@"; printf '\n'; "$@"; }

printf 'RailShack PITR acceptance run: %s\nRepo: %s\n' "$(date -u -Is)" "$REPO"
printf 'Safety: this script NEVER runs terraform apply/destroy or deletes production resources.\n'

# 1. Tooling and source-level validation
for c in bash git terraform helm aws kubectl docker python3; do need "$c" || true; done
if (( FAIL > 0 )); then echo 'Install missing tools and rerun.'; exit 2; fi
cd "$REPO"
BRANCH="$(git branch --show-current)"
[[ "$BRANCH" == "feature/railshack-pitr-lifecycle" ]] && ok "Expected feature branch: $BRANCH" || { fail "Unexpected branch: $BRANCH"; }
run git diff --check && ok 'git diff --check'
run bash -n "$ROOT"/lifecycle/scripts/*.sh && ok 'Lifecycle shell syntax'
run terraform fmt -check -recursive "$ROOT" && ok 'Terraform formatting'
for d in stacks/foundation stacks/workloads bootstrap/state-backend; do
  if terraform -chdir="$ROOT/$d" init -backend=false -input=false >/dev/null && terraform -chdir="$ROOT/$d" validate; then ok "Terraform validate: $d"; else fail "Terraform validate: $d"; fi
done

# 2. Persistent backup plan: permit output-only drift, forbid any resource action.
PLAN="$(mktemp)"; SHOW="$(mktemp)"; trap 'rm -f "$PLAN" "$SHOW"' EXIT
if terraform -chdir="$ROOT/stacks/persistent-backup" plan -input=false -no-color -out="$PLAN"; then
  terraform -chdir="$ROOT/stacks/persistent-backup" show -no-color "$PLAN" > "$SHOW"
  if grep -Eq 'will be (created|updated|destroyed)|must be replaced|-/\+|\+/-' "$SHOW"; then
    fail 'Persistent-backup plan contains infrastructure resource actions; do NOT apply.'
  else
    ok 'Persistent-backup plan has no infrastructure resource actions'
  fi
else
  fail 'Persistent-backup Terraform plan failed'
fi

# 3. Helm chart rendering and required objects
HELM_TEST_ARGS=(--set-string postgresPassword=validation-only --set-string pgbackrest.bucket=validation-bucket --set-string pgbackrest.region=us-east-1 --set-string serviceAccount.roleArn=arn:aws:iam::111111111111:role/validation-only)
if helm lint "$ROOT/charts/postgresql" "${HELM_TEST_ARGS[@]}"; then ok 'PostgreSQL Helm lint'; else fail 'Helm lint'; fi
RENDER="$(mktemp)"
if helm template railshack-postgresql "$ROOT/charts/postgresql" -n data "${HELM_TEST_ARGS[@]}" > "$RENDER"; then
  grep -q 'archive_command' "$RENDER" && grep -q 'pgbackrest-config' "$RENDER" && grep -q 'serviceAccountName:' "$RENDER" \
    && ok 'Rendered chart contains archive command, pgBackRest config and service account' || fail 'Rendered chart missing required pgBackRest resources'
else fail 'Helm template'; fi
rm -f "$RENDER"

# 4. Docker image: build and verify the binary. Dockerfile must exist in the repo.
DOCKERFILE="$ROOT/images/postgresql-pgbackrest/Dockerfile"
IMAGE="${PGRESTORE_TEST_IMAGE:-railshack-postgres-pgbackrest:acceptance}"
if [[ -f "$DOCKERFILE" ]]; then
  if docker build -f "$DOCKERFILE" -t "$IMAGE" "$ROOT/images/postgresql-pgbackrest"; then
    docker run --rm "$IMAGE" pgbackrest version && ok "Custom image built; pgBackRest binary works ($IMAGE)" || fail 'pgBackRest binary check in image'
  else fail 'Docker image build'; fi
else fail "Missing Dockerfile: $DOCKERFILE"; fi

# 5. AWS read-only checks: Foundation-managed fresh bucket, versioning and SSE-KMS.
: "${AWS_REGION:=us-east-1}"
: "${POSTGRES_BACKUP_BUCKET:=$(terraform -chdir="$ROOT/stacks/foundation" output -raw postgres_backup_bucket_name 2>/dev/null || true)}"
if aws sts get-caller-identity --output json; then ok 'AWS caller identity'; else fail 'AWS credentials'; fi
if [[ -z "$POSTGRES_BACKUP_BUCKET" || "$POSTGRES_BACKUP_BUCKET" == null ]]; then
  warn 'Foundation output unavailable; run this AWS check after Foundation apply'
else
  if aws s3api head-bucket --bucket "$POSTGRES_BACKUP_BUCKET" --region "$AWS_REGION"; then ok 'Foundation backup bucket reachable'; else fail 'Foundation backup bucket not reachable'; fi
  VER="$(aws s3api get-bucket-versioning --bucket "$POSTGRES_BACKUP_BUCKET" --region "$AWS_REGION" --query Status --output text 2>/dev/null || true)"
  [[ "$VER" == Enabled ]] && ok 'S3 versioning enabled' || fail "S3 versioning expected Enabled, got: $VER"
  ENC="$(aws s3api get-bucket-encryption --bucket "$POSTGRES_BACKUP_BUCKET" --region "$AWS_REGION" --query 'ServerSideEncryptionConfiguration.Rules[0].ApplyServerSideEncryptionByDefault.SSEAlgorithm' --output text 2>/dev/null || true)"
  [[ "$ENC" == aws:kms ]] && ok 'S3 default encryption is SSE-KMS' || fail "S3 encryption is $ENC; expected aws:kms"
fi

# 6. IRSA role existence and exact service-account trust.
ROLE_ARN="${PGRESTORE_TEST_ROLE_ARN:-}"
if [[ -z "$ROLE_ARN" ]]; then
  ROLE_ARN="$(terraform -chdir="$ROOT/stacks/foundation" output -raw pgbackrest_role_arn 2>/dev/null || true)"
fi
if [[ -z "$ROLE_ARN" || "$ROLE_ARN" == "null" ]]; then
  warn 'pgbackrest_role_arn output unavailable; cannot verify IRSA role'
else
  ROLE_NAME="${ROLE_ARN##*/}"
  if aws iam get-role --role-name "$ROLE_NAME" --output json > /tmp/railshack-pgbackrest-role.json; then
    python3 - "$ROLE_ARN" /tmp/railshack-pgbackrest-role.json <<'PY'
import json,sys
arn,path=sys.argv[1:]
r=json.load(open(path))['Role']
trust=r['AssumeRolePolicyDocument']
if isinstance(trust,str): trust=json.loads(trust)
subs=[]
for st in trust.get('Statement',[]):
 c=st.get('Condition',{})
 for group in ('StringEquals','StringLike'):
  for k,v in c.get(group,{}).items():
   if k.endswith(':sub'): subs.extend(v if isinstance(v,list) else [v])
if 'system:serviceaccount:data:postgresql' not in subs:
 raise SystemExit('IRSA trust does not include system:serviceaccount:data:postgresql')
print('IRSA trust subject verified:', ','.join(subs))
PY
    ok 'IRSA role exists and trusts data/postgresql service account' || fail 'IRSA trust policy mismatch'
    aws iam list-role-policies --role-name "$ROLE_NAME" --output json
    aws iam list-attached-role-policies --role-name "$ROLE_NAME" --output json
  else fail "IRSA role not found/readable: $ROLE_NAME"; fi
fi

# 7. Live cluster and primary pod checks.
CLUSTER="${EKS_CLUSTER_NAME:-}"
if [[ -z "$CLUSTER" ]]; then CLUSTER="$(terraform -chdir="$ROOT/stacks/foundation" output -raw eks_cluster_name 2>/dev/null || true)"; fi
if [[ -n "$CLUSTER" && "$CLUSTER" != null ]]; then
  aws eks describe-cluster --name "$CLUSTER" --region "$AWS_REGION" --query 'cluster.status' --output text | grep -qx ACTIVE \
    && ok "EKS cluster ACTIVE: $CLUSTER" || fail "EKS cluster not ACTIVE: $CLUSTER"
else warn 'EKS cluster name unavailable; live Kubernetes tests skipped'; fi
if kubectl get nodes >/dev/null 2>&1; then
  ok 'kubectl can access cluster'
  kubectl get nodes -o wide
  kubectl get pods -n data -o wide
  POD="${POSTGRES_POD:-postgresql-0}"
  if kubectl get pod "$POD" -n data >/dev/null 2>&1; then
    kubectl get pod "$POD" -n data -o jsonpath='{.spec.serviceAccountName}{"\n"}{.spec.containers[0].image}{"\n"}'
    kubectl exec -n data "$POD" -c postgresql -- pgbackrest version && ok 'pgBackRest executable available in live PostgreSQL pod' || fail 'pgBackRest executable missing in live pod'
    kubectl exec -n data "$POD" -c postgresql -- pgbackrest --stanza=railshack check && ok 'Live pgBackRest repository check' || fail 'Live pgBackRest repository check'
  else warn "PostgreSQL pod $POD not found; live database checks skipped"; fi
else warn 'kubectl cannot access an active cluster; live Kubernetes checks skipped'; fi

# 8. Real backup + WAL + isolated restore are opt-in because they write backup data and create a disposable namespace/PVC.
if [[ "${RUN_LIVE_PITR:-NO}" == YES ]]; then
  : "${PITR_TARGET_TIME:?Set PITR_TARGET_TIME to an explicit UTC timestamp for restore test}"
  : "${RESTORE_VALIDATION_SQL:?Set RESTORE_VALIDATION_SQL to a meaningful RailShack data assertion}"
  : "${PGRESTORE_TEST_IMAGE:?Set PGRESTORE_TEST_IMAGE to the image just built/pushed and pullable by EKS nodes}"
  : "${PGRESTORE_TEST_ROLE_ARN:=$ROLE_ARN}"
  : "${CREATE_STANZA:=false}"
  CREATE_STANZA="$CREATE_STANZA" bash "$ROOT/lifecycle/scripts/pitr-full-backup.sh" && ok 'Full pgBackRest backup' || fail 'Full backup failed'
  BEFORE_WAL="$(kubectl exec -n data "${POSTGRES_POD:-postgresql-0}" -c postgresql -- psql -X -U postgres -d postgres -Atc 'SELECT COALESCE(last_archived_wal, '') FROM pg_stat_archiver' | tr -d '\r')"
  kubectl exec -n data "${POSTGRES_POD:-postgresql-0}" -c postgresql -- psql -X -U postgres -d postgres -v ON_ERROR_STOP=1 -c 'SELECT pg_switch_wal();' && ok 'WAL switch requested' || fail 'WAL switch failed'
  WAL_ADVANCED=false
  for _ in $(seq 1 60); do
    AFTER_WAL="$(kubectl exec -n data "${POSTGRES_POD:-postgresql-0}" -c postgresql -- psql -X -U postgres -d postgres -Atc 'SELECT COALESCE(last_archived_wal, '') FROM pg_stat_archiver' | tr -d '\r')"
    if [[ -n "$AFTER_WAL" && "$AFTER_WAL" != "$BEFORE_WAL" ]]; then WAL_ADVANCED=true; break; fi
    sleep 5
  done
  [[ "$WAL_ADVANCED" == true ]] && ok "New WAL archived to S3: $AFTER_WAL" || fail 'WAL did not advance to a newly archived segment within 5 minutes'
  bash "$ROOT/lifecycle/scripts/pitr-verify-wal.sh" && ok 'WAL archive/repository verification' || fail 'WAL verification failed'
  bash "$ROOT/lifecycle/scripts/pitr-restore-test.sh" && ok 'Isolated PVC PITR restore and SQL assertion' || fail 'Isolated PITR restore failed'
else
  warn 'RUN_LIVE_PITR is not YES: real backup/WAL/PVC restore not executed'
fi

# 9. Destroy/rebuild safety checks only. Never execute lifecycle actions here.
if grep -q 'terraform -chdir=.*stacks/workloads.*destroy' "$ROOT/lifecycle/scripts/safe-destroy.sh" \
 && grep -q 'terraform -chdir=.*stacks/foundation.*apply' "$ROOT/lifecycle/scripts/safe-destroy.sh" \
 && ! grep -Eq 'stacks/(persistent-backup|state-backend).*destroy|stacks/foundation.*destroy' "$ROOT/lifecycle/scripts/safe-destroy.sh"; then
  ok 'Destroy script targets workloads + EKS toggle only; persistent backup/state stack not destroyed'
else fail 'Destroy script safety scope needs manual review'; fi
bash -n "$ROOT/lifecycle/scripts/rebuild-infrastructure.sh" && ok 'Rebuild script shell syntax'
warn 'Destroy/rebuild execution is intentionally NOT performed by this acceptance runner.'

printf '\n===== ACCEPTANCE SUMMARY =====\nPASS=%s WARN=%s FAIL=%s\nLOG=%s\n' "$PASS" "$WARN" "$FAIL" "$LOG"
if (( FAIL > 0 )); then exit 1; fi
if (( WARN > 0 )); then exit 3; fi
echo 'All enabled acceptance checks passed. This is not authorization to destroy production resources.'
