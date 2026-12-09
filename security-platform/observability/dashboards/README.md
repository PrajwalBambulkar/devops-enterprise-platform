# Enterprise Grafana Dashboards

Dashboards are maintained as Kubernetes ConfigMaps.

## Kubernetes Platform Overview
- Ready node count
- RailShack running pod count
- Container restart count
- Node CPU usage
- Node memory usage
- Pod status by namespace

## Provisioning
Grafana sidecar discovers ConfigMaps labelled:
grafana_dashboard: "1"

Dashboard definitions are deployed through Argo CD.
