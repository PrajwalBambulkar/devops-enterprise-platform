# RailShack infrastructure implementation status

This repository contains the AWS foundation, EKS workloads, PostgreSQL persistence, weekend lifecycle automation, and infrastructure security/monitoring integrations.

## Implemented in source

- Terraform S3 remote state bootstrap with versioning, encryption, public-access block, HTTPS-only policy, native S3 lockfile support, and `prevent_destroy`.
- VPC with two AZs, public/private/isolated data subnets, IGW, optional shared NAT, S3 Gateway endpoint, VPC Flow Logs (30-day retention), and default security-group lockdown.
- EKS 1.36 (one minor behind 1.37 as of 2026-11-26), managed node group, core add-ons, EBS CSI driver, IRSA roles for EBS CSI and AWS Load Balancer Controller, and an EKS access entry for the GitHub Terraform apply role.
- `enable_eks` lifecycle switch. `false` destroys EKS-scoped resources while retaining VPC, Terraform state, PostgreSQL backup bucket, EBS volume, and EBS snapshot.
- PostgreSQL StatefulSet via local Helm chart; gp3 encrypted EBS PVC; StatefulSet PVC retention policy; static PV re-import pinned to original AZ.
- S3 logical PostgreSQL backup, EBS snapshot, lifecycle metadata capture, missing-volume recreation from snapshot, and database verification scripts.
- Scheduled Friday/Saturday shutdown and Monday startup workflows, disabled until `ENABLE_WEEKEND_LIFECYCLE=true`; manual workflows require typed confirmation. Shutdown first pauses Argo CD reconciliation and waits for controller-managed ALB/NLB cleanup to avoid orphaned load balancers.
- Argo CD, AWS Load Balancer Controller, Redis cache, Kyverno, Falco, Trivy Operator, kube-prometheus-stack.
- Sample Kyverno policies and NetworkPolicy; Trivy infrastructure scan, reusable Docker Hub microservice CI workflow, and manual OWASP ZAP DAST workflow.

## Not included because source repository was not supplied

- The actual 50 RailShack microservice source trees and their individual Dockerfiles/Helm charts.
- The separate `enterprise-gitops` repository and its production Argo CD ApplicationSet repository URL/path. A sample policy directory is provided here, but application-specific GitOps wiring must be connected to the actual GitOps repo.
- A SonarQube server deployment/license and project token. The reusable microservice CI template is ready for integration, but SonarQube server credentials/URL are not fabricated.

## Critical prerequisites

- No AWS resource has been created by preparing this package. No Terraform apply has been run.
- Replace GitHub owner/repository placeholders and the EKS public API CIDR before deployment.
- Bootstrap the state bucket, configure GitHub variables/secrets, and attach the reviewed least-privilege policy template to the GitHub Terraform apply role.
- Review chart/image versions and run the validation commands in `docs/VALIDATION.md`.
- Perform one manual weekend shutdown/startup recovery test before setting `ENABLE_WEEKEND_LIFECYCLE=true`.
- EBS and S3 backups incur ongoing charges; EBS is AZ-bound. Preserve the VPC and original AZs.

## Validation status

Source package checks (ZIP integrity, YAML parse, shell syntax, JSON parse) are performed during packaging. Terraform CLI validation is not claimed unless `terraform fmt`, `init`, `validate`, and plan have actually been run in a configured environment.
