#!/usr/bin/env bash
set -Eeuo pipefail
set +x
: "${AWS_REGION:?AWS_REGION is required}"
: "${EKS_CLUSTER_NAME:?EKS_CLUSTER_NAME is required}"

# Stop Argo CD reconciliation first so deleted Ingress/LoadBalancer objects are not recreated.
kubectl scale statefulset/argocd-application-controller -n argocd --replicas=0 --timeout=120s 2>/dev/null || true
kubectl scale deployment/argocd-applicationset-controller -n argocd --replicas=0 --timeout=120s 2>/dev/null || true

# Let AWS Load Balancer Controller process finalizers and delete the AWS load balancers.
kubectl delete ingress --all --all-namespaces --wait=true --timeout=10m || true
kubectl delete service --all --all-namespaces --field-selector spec.type=LoadBalancer --wait=true --timeout=10m || true

for attempt in $(seq 1 60); do
  FOUND=""
  ARNS="$(aws elbv2 describe-load-balancers --region "$AWS_REGION" --query 'LoadBalancers[].LoadBalancerArn' --output text 2>/dev/null || true)"
  for ARN in $ARNS; do
    TAG_CLUSTER="$(aws elbv2 describe-tags --resource-arns "$ARN" --region "$AWS_REGION" --query "TagDescriptions[0].Tags[?Key=='elbv2.k8s.aws/cluster'].Value | [0]" --output text 2>/dev/null || true)"
    if [[ "$TAG_CLUSTER" == "$EKS_CLUSTER_NAME" ]]; then
      FOUND+=" $ARN"
    fi
  done
  if [[ -z "$FOUND" ]]; then
    echo "No AWS Load Balancers tagged for ${EKS_CLUSTER_NAME} remain."
    exit 0
  fi
  echo "Waiting for controller-managed load balancers to be deleted:${FOUND}"
  sleep 10
done

echo "Load balancers tagged for ${EKS_CLUSTER_NAME} still exist. Refusing to delete EKS to avoid orphaned AWS resources." >&2
exit 1
