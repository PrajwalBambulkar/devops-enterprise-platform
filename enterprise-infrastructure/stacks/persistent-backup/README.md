# Deprecated: PostgreSQL backup bucket is managed by Foundation

Do not initialize or apply this stack. The single primary pgBackRest bucket, its KMS key,
versioning, lifecycle policy, and cross-region replication are managed by
`../foundation`. Workloads consume Foundation outputs. This directory is retained only
as a migration marker for old repository layouts; it must not create another bucket.
