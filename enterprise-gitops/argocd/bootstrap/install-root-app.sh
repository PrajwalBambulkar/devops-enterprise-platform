#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="argocd"
ROOT_APP="enterprise-gitops/argocd/bootstrap/root-app.yaml"

echo "Checking Kubernetes connection..."
kubectl cluster-info

echo "Checking Argo CD namespace..."
kubectl get namespace "$NAMESPACE"

echo "Waiting for Argo CD Application CRD..."
kubectl wait \
  --for=condition=Established \
  --timeout=180s \
  crd/applications.argoproj.io

echo "Applying Argo CD root application..."
kubectl apply -f "$ROOT_APP"

echo "Root application bootstrap completed."
kubectl get applications -n "$NAMESPACE"
