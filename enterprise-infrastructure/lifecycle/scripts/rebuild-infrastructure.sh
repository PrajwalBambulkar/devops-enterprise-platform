#!/usr/bin/env bash
set -Eeuo pipefail
set +x
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
: "${AWS_REGION:=us-east-1}"
: "${TF_STATE_BUCKET:?Set TF_STATE_BUCKET to the bootstrapped Terraform state bucket}"
: "${TF_STATE_KMS_KEY_ARN:?Set TF_STATE_KMS_KEY_ARN from bootstrap output}"
: "${TF_VAR_postgres_password:?Set TF_VAR_postgres_password}"
: "${TF_VAR_auth_secret:?Set TF_VAR_auth_secret}"
: "${TF_VAR_grafana_admin_password:?Set TF_VAR_grafana_admin_password}"

TF_BACKEND_ARGS=(-backend-config="bucket=$TF_STATE_BUCKET" -backend-config='key=railshack/foundation/terraform.tfstate' -backend-config="region=$AWS_REGION" -backend-config='encrypt=true' -backend-config="kms_key_id=$TF_STATE_KMS_KEY_ARN" -backend-config='use_lockfile=true')
terraform -chdir="$ROOT/stacks/foundation" init -input=false -reconfigure "${TF_BACKEND_ARGS[@]}"
terraform -chdir="$ROOT/stacks/foundation" apply -input=false -auto-approve -var='enable_eks=true'
CLUSTER="$(terraform -chdir="$ROOT/stacks/foundation" output -raw eks_cluster_name)"
aws eks wait cluster-active --name "$CLUSTER" --region "$AWS_REGION"
aws eks update-kubeconfig --name "$CLUSTER" --region "$AWS_REGION"

export POSTGRES_BACKUP_BUCKET="$(terraform -chdir="$ROOT/stacks/foundation" output -raw postgres_backup_bucket_name)"
export TF_VAR_pgbackrest_bucket_name="$POSTGRES_BACKUP_BUCKET"
export TF_VAR_pgbackrest_role_arn="$(terraform -chdir="$ROOT/stacks/foundation" output -raw pgbackrest_role_arn)"
export TF_VAR_alb_controller_role_arn="$(terraform -chdir="$ROOT/stacks/foundation" output -raw alb_controller_role_arn)"
export TF_VAR_eks_cluster_name="$CLUSTER"
export PGRESTORE_TEST_ROLE_ARN="$TF_VAR_pgbackrest_role_arn"
if [[ -n "${GITHUB_ENV:-}" ]]; then
  {
    echo "POSTGRES_BACKUP_BUCKET=$POSTGRES_BACKUP_BUCKET"
    echo "PGRESTORE_TEST_ROLE_ARN=$PGRESTORE_TEST_ROLE_ARN"
  } >> "$GITHUB_ENV"
fi

# Reuse the retained data volume, or recreate it from the completed EBS snapshot.
ENV_FILE="$(mktemp)"
GITHUB_ENV="$ENV_FILE" AWS_REGION="$AWS_REGION" POSTGRES_BACKUP_BUCKET="$POSTGRES_BACKUP_BUCKET" bash "$ROOT/lifecycle/scripts/ensure-ebs-volume.sh"
# shellcheck disable=SC1090
source "$ENV_FILE"
rm -f "$ENV_FILE"
export TF_VAR_postgres_ebs_volume_id="$POSTGRES_EBS_VOLUME_ID"
export TF_VAR_postgres_ebs_volume_az="$POSTGRES_EBS_VOLUME_AZ"
export TF_VAR_postgres_storage_size="$POSTGRES_STORAGE_SIZE"

terraform -chdir="$ROOT/stacks/workloads" init -input=false -reconfigure \
  -backend-config="bucket=$TF_STATE_BUCKET" \
  -backend-config='key=railshack/workloads/terraform.tfstate' \
  -backend-config="region=$AWS_REGION" -backend-config='encrypt=true' -backend-config="kms_key_id=$TF_STATE_KMS_KEY_ARN" -backend-config='use_lockfile=true'
terraform -chdir="$ROOT/stacks/workloads" apply -input=false -auto-approve
kubectl rollout status statefulset/postgresql -n data --timeout=1200s
bash "$ROOT/lifecycle/scripts/verify-postgres.sh"
echo "Rebuild complete. Backup bucket: $POSTGRES_BACKUP_BUCKET. Do not enable app traffic until application-specific validation passes."
