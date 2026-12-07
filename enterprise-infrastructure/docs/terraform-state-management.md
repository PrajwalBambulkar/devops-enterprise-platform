# Terraform State Management

All stacks use the same versioned, encrypted S3 bucket with separate state keys and native S3 lockfiles (`use_lockfile=true`).

| Stack | State key |
|---|---|
| Bootstrap | Local state initially; store securely after bootstrap |
| Foundation | `railshack/foundation/terraform.tfstate` |
| Workloads | `railshack/workloads/terraform.tfstate` |

Foundation owns VPC, GitHub OIDC roles, PostgreSQL backup bucket, and an optional EKS module controlled by `enable_eks`. Workloads owns Helm/Kubernetes releases and is destroyed before EKS during weekend shutdown. The foundation state and backup bucket remain available across EKS deletion/recreation.

Never commit state files, backend credentials, `.tfvars` secrets, or plans containing sensitive values.
