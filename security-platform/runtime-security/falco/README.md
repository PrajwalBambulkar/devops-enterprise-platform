# Falco Runtime Security

## Purpose
Detect suspicious runtime activity in Kubernetes workloads.

## Initial detection scope
- Shell execution inside RailShack containers.
- Writes to sensitive system files.
- Common privilege escalation utilities.

## Deployment
Falco is managed through Helm and Argo CD.

Custom rules are maintained in this directory.
They must be mounted into Falco through the Helm configuration
before they become active.

## Operational guidance
- Start with alert-only monitoring.
- Review false positives.
- Forward alerts to a centralized monitoring or incident-management system.
- Do not treat detections as automatic remediation.

## Custom rules integration

Custom rules are maintained in:
`security-platform/runtime-security/falco/helm-values.yaml`

Argo CD loads this file as an additional Helm values source.
The Falco chart creates the rules ConfigMap and mounts the file
under `/etc/falco/rules.d`.

The custom rules are intended for alert-only detection.
