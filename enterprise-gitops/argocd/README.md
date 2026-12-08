# RailShack Argo CD

## Purpose
Argo CD manages Kubernetes deployments using GitOps.

## Installation

helm repo add argo https://argoproj.github.io/argo-helm
helm repo update

kubectl create namespace argocd

helm upgrade --install argocd argo/argo-cd \
  --namespace argocd \
  --version <PINNED_CHART_VERSION> \
  -f enterprise-gitops/argocd/helm/values.yaml

## Bootstrap

kubectl apply -f enterprise-gitops/argocd/bootstrap/root-app.yaml

## Verification

kubectl get pods -n argocd
kubectl get applications -n argocd

## Security

- Use HTTPS for Argo CD access.
- Configure Git repository credentials securely.
- Do not commit GitHub tokens or passwords.
- Restrict Argo CD administrative access.
