# RailShack Network Security

## Baseline
- Default-deny ingress for RailShack workloads.
- Allow internal RailShack pod-to-pod communication.
- Allow application ingress from the EKS VPC on TCP 8080.
- Allow monitoring namespace to scrape Redis and PostgreSQL exporters.

## Egress
Egress is intentionally not restricted yet. External APIs, DNS,
database connectivity and other dependencies must be mapped first.

## Deployment prerequisites
- Kubernetes NetworkPolicy enforcement must be enabled in the cluster CNI.
- Confirm the VPC CIDR before deployment.
- Validate ALB-to-pod connectivity after deployment.
- Confirm monitoring namespace labels match the policy selector.

## Future improvements
Replace broad internal namespace access with service-specific selectors
and ports after mapping all microservice dependencies.
