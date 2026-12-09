# Monitoring Platform

Managed through Argo CD in the monitoring namespace.

## Components
- Prometheus: metrics collection and storage
- Alertmanager: alert routing
- Grafana: dashboards and visualization
- Prometheus Operator: monitoring resource management
- kube-state-metrics: Kubernetes object metrics
- node-exporter: node-level metrics

## Initial sizing
- Prometheus: 20Gi PVC, 7-day retention
- Grafana: 5Gi PVC
- Alertmanager: 2Gi PVC, 72-hour retention

## Prerequisites
Create the Kubernetes Secret `grafana-admin` in namespace `monitoring`
using a secure credential source before Grafana starts.

Required keys:
- admin-user
- admin-password

Do not commit credentials to Git.

## Storage
Persistent volumes must use an EKS-compatible StorageClass.
Review actual node capacity and EBS costs before deployment.
