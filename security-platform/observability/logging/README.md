# Centralized Logging Platform

## Components
- Loki: centralized log storage and querying.
- Grafana Alloy: Kubernetes log collection and forwarding.
- Grafana: log exploration and dashboards.

## Collection scope
- railshack
- monitoring
- falco
- kyverno
- trivy-system
- loki

## Storage
Initial Loki configuration uses filesystem storage and a 20Gi PVC.
This is for the learning environment, not production HA.

Production architecture should use AWS S3 object storage,
appropriate retention, backups and access controls.

## Security
- No credentials stored in Git.
- Internal Loki service endpoint.
- Namespace-scoped log collection.
- Review sensitive data and secrets before shipping application logs.
