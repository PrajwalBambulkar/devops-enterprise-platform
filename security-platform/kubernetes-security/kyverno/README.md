# Kyverno Kubernetes Security

## Purpose
Manage Kubernetes admission policies as code.

## Initial policy scope
- Namespace: railshack
- Policy mode: Audit
- Policy resource: ClusterPolicy

## Policies
- require-non-root.yaml
- disallow-privileged.yaml
- require-resource-limits.yaml

## Deployment ownership
Kyverno is deployed through the Argo CD Application:
enterprise-gitops/argocd/applications/kyverno.yaml

Policies are stored in this directory and will be reconciled
through a separate Argo CD Application after Kyverno is installed.

## Enforcement strategy
1. Audit existing workloads.
2. Review policy reports and exceptions.
3. Fix application manifests.
4. Expand policy coverage.
5. Move approved policies to Enforce.

## Additional supply-chain policy
- restrict-image-registries.yaml

## Registry baseline
- Docker Hub (docker.io)
- Quay.io (quay.io)
- Unqualified Docker Hub image references

All policies initially use Audit mode.
