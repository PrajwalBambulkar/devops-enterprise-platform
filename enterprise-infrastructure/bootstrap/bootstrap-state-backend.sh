#!/usr/bin/env bash
set -Eeuo pipefail
set +x
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
command -v terraform >/dev/null || { echo "terraform CLI is required" >&2; exit 2; }
command -v aws >/dev/null || { echo "AWS CLI is required" >&2; exit 2; }
aws sts get-caller-identity
terraform -chdir="$HERE/state-backend" init -input=false
terraform -chdir="$HERE/state-backend" fmt -check
terraform -chdir="$HERE/state-backend" validate
PLAN="$(mktemp)"
trap 'rm -f "$PLAN"' EXIT
terraform -chdir="$HERE/state-backend" plan -input=false -out="$PLAN"
echo
 echo "Review the plan above. It creates the remote Terraform state bucket, KMS key, and DR/logging resources."
read -r -p "Type CREATE_STATE_BACKEND to apply this bootstrap plan: " CONFIRM
[[ "$CONFIRM" == CREATE_STATE_BACKEND ]] || { echo "Cancelled; no resources created."; exit 1; }
terraform -chdir="$HERE/state-backend" apply -input=false "$PLAN"
BUCKET="$(terraform -chdir="$HERE/state-backend" output -raw state_bucket_name)"
REGION="$(terraform -chdir="$HERE/state-backend" output -raw state_bucket_region)"
KMS_ARN="$(terraform -chdir="$HERE/state-backend" output -raw state_kms_key_arn)"
printf '\nTerraform remote-state backend created.\nTF_STATE_BUCKET=%s\nAWS_REGION=%s\nTF_STATE_KMS_KEY_ARN=%s\n' "$BUCKET" "$REGION" "$KMS_ARN"
printf 'Configure GitHub Actions variables TF_STATE_BUCKET, AWS_REGION, TF_STATE_KMS_KEY_ARN, and TF_APPLY_ROLE_ARN.\n'
printf 'Then initialize Foundation and Workloads with their backend.hcl files.\n'
