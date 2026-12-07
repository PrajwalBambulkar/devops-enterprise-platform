#!/usr/bin/env bash
set -Eeuo pipefail
: "${GITOPS_REPO_URL:?Set the GITOPS_REPO_URL repository variable to the actual enterprise-gitops Git URL}"
GITOPS_REVISION="${GITOPS_REVISION:-main}"
GITOPS_SERVICES_PATH="${GITOPS_SERVICES_PATH:-services/*}"

# The source repository was not included in the uploaded infrastructure archive.
# This creates an ApplicationSet only after the user supplies the real GitOps repo.
cat > /tmp/railshack-applicationset.yaml <<EOF
apiVersion: argoproj.io/v1alpha1
kind: ApplicationSet
metadata:
  name: railshack-microservices
  namespace: argocd
spec:
  generators:
    - git:
        repoURL: ${GITOPS_REPO_URL}
        revision: ${GITOPS_REVISION}
        directories:
          - path: ${GITOPS_SERVICES_PATH}
  template:
    metadata:
      name: '{{path.basename}}'
    spec:
      project: default
      source:
        repoURL: ${GITOPS_REPO_URL}
        targetRevision: ${GITOPS_REVISION}
        path: '{{path}}'
      destination:
        server: https://kubernetes.default.svc
        namespace: '{{path.basename}}'
      syncPolicy:
        automated:
          prune: true
          selfHeal: true
        syncOptions:
          - CreateNamespace=true
EOF
kubectl apply -f /tmp/railshack-applicationset.yaml
