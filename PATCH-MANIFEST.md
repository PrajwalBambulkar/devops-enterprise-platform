# Patch manifest

This ZIP is an overlay for the uploaded `devops-enterprise-platform` repository. Extract it from the repository root; it contains only changed/new files and intentionally does not include real tfvars, credentials, Terraform state, or provider caches.

Key files changed:
- `enterprise-infrastructure/stacks/foundation/{main.tf,variables.tf,outputs.tf,backend.tf}`: Foundation-owned new SSE-KMS backup bucket; EKS receives that bucket and KMS ARN; replication covers every object prefix; backup lifecycle retention is scoped so pgBackRest repository data is not aged out by the logical-dump rule.
- `enterprise-infrastructure/modules/eks/{main.tf,variables.tf}`: IRSA policy includes S3 and KMS permissions for the Foundation repository.
- `enterprise-infrastructure/stacks/workloads/variables.tf`: removes old hardcoded bucket default; requires Foundation bucket and role outputs.
- `enterprise-infrastructure/charts/postgresql`: removes old account-specific bucket/role defaults and requires explicit Helm values.
- `enterprise-infrastructure/bootstrap`: adds state backend bootstrap helper and state KMS output.
- `enterprise-infrastructure/lifecycle/scripts`: fixes first-run stanza bootstrap, safe shutdown ordering, logical backup/EBS snapshot, retained-volume reattach/recreate, restore validation, and static acceptance checks.
- Root `.github/workflows`: adds an active daily pgBackRest workflow and fixes Friday/Monday workflows to use runtime Foundation outputs and the remote-state KMS key.
- `stacks/persistent-backup`: marked deprecated so it cannot create a duplicate backup bucket.

Before applying: rotate the PostgreSQL, application auth, and Grafana credentials found in the uploaded source archive. Remove tracked real `terraform.tfvars` from Git and use GitHub Secrets. The patch `.gitignore` protects future local tfvars files but does not untrack existing files.

Validation performed while building this patch: `bash -n` on lifecycle/bootstrap scripts; YAML parsing on root GitHub workflows; stale hardcoded old bucket/role/SSE-S3 override scan. Terraform and Helm CLIs were not installed in the patch environment, and no AWS deployment/backup/restore was run. Do not interpret static checks as live PITR acceptance.
