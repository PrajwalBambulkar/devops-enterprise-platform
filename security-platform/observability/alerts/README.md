# Enterprise Platform Alerting

PrometheusRule resources managed through Argo CD.

## Alert categories
- Kubernetes workload health
- Container restarts
- Node availability
- CPU and memory pressure
- Persistent volume capacity

## Severity
- Critical: immediate operational attention
- Warning: investigate before service degradation

## Notification routing
Alertmanager notification receivers must be configured separately.
No email, Slack or PagerDuty credentials are stored in Git.
