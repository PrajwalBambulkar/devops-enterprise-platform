# Validation and rollout checklist

Run before any apply:

```bash
terraform -chdir=bootstrap/state-backend init -backend=false
terraform -chdir=bootstrap/state-backend validate
terraform -chdir=stacks/foundation init -backend=false
terraform -chdir=stacks/foundation validate
terraform -chdir=stacks/workloads init -backend=false
terraform -chdir=stacks/workloads validate
helm lint charts/postgresql
helm template railshack-postgresql charts/postgresql -n data \
  --set-string pgbackrest.bucket=BUCKET_FROM_FOUNDATION_OUTPUT \
  --set-string pgbackrest.region=us-east-1 \
  --set-string serviceAccount.roleArn=ROLE_ARN_FROM_FOUNDATION_OUTPUT \
  --set-string postgresPassword=validation-only
bash -n lifecycle/scripts/*.sh
```

The Foundation and Workloads remote-state plans require the state bucket created by `bootstrap/state-backend`. Workloads also require a reachable EKS cluster and Foundation outputs. Review plans for unexpected replacements/deletions before applying.

After deployment, validate in order: pgBackRest stanza/full backup, WAL advancement to a new archived segment, isolated PITR restore, `pg_is_in_recovery() = false`, and a meaningful application SQL assertion. Only then conduct a disposable destroy/rebuild drill. The scheduled workflows must remain disabled until that entire drill passes.

This repository also contains microservice CI and security workflows. Their successful static validation does not prove database recovery or DR replication; inspect S3 replication status for actual replicated objects after the first backup.
