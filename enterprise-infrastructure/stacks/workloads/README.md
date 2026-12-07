# Workloads stack

This stack installs platform components into an existing EKS cluster. It is intentionally destroyed before EKS during Option B weekend shutdown.

## Installed components

- AWS Load Balancer Controller (IRSA role is created by foundation)
- Argo CD
- PostgreSQL StatefulSet using the local `charts/postgresql` chart
- Redis non-persistent cache using the local `charts/redis` chart
- Kyverno and initial audit-mode policy chart
- Falco runtime security
- Trivy Operator
- kube-prometheus-stack with ephemeral monitoring storage

## PostgreSQL persistence

The PostgreSQL StatefulSet creates PVC `postgresql-data-postgresql-0` using the encrypted `gp3-retain` StorageClass. Both the StorageClass and PV use `Retain`. The StatefulSet PVC retention policy is `Retain` on scale-down and deletion. During Monday recovery, `postgres_ebs_volume_id` and `postgres_ebs_volume_az` cause Terraform to create a static EBS CSI PV pre-bound to that PVC.

The PostgreSQL password is provided through `postgres_password`. It is marked sensitive but will still be stored in Terraform/Helm state. Protect the remote state bucket and never commit tfvars.

## Initial apply

1. Configure the remote backend using `backend.hcl.example`.
2. Supply strong secrets via ignored tfvars or CI secrets.
3. Get `alb_controller_role_arn` from foundation output.
4. Run `terraform init`, `validate`, and a reviewed `plan`.
5. Apply only after explicit approval.

## Weekend lifecycle

Do not run `terraform destroy` for this stack manually as part of the weekend process. Use the guarded `weekend-shutdown.yml` workflow so PostgreSQL is backed up, scaled down, snapshotted, metadata is saved, then the workloads stack is destroyed before EKS. Monday startup recreates EKS and reimports the volume.
