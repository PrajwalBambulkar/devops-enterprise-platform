# Trivy Operator

## Purpose
Kubernetes-native vulnerability and configuration security scanning.

## Scope
Initial target namespace: railshack

## Enabled assessments
- Container image vulnerability scanning
- Kubernetes configuration audits
- RBAC assessment
- Infrastructure assessment
- Cluster compliance
- SBOM generation
- Exposed secret scanning

## Severity
HIGH and CRITICAL findings are selected in Trivy configuration.

## Deployment
Managed by Argo CD.

Helm chart version: 0.38.1

## Operational notes
- Scan jobs are concurrency-limited.
- Only current workload revisions are scanned.
- Reports are stored as Kubernetes custom resources.
- Review findings before introducing enforcement or deployment gates.
