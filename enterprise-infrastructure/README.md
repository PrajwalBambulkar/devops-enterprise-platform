# RailShack Enterprise Infrastructure

This package is the `enterprise-infrastructure` repository. Read `IMPLEMENTATION-STATUS.md`, `lifecycle/README.md`, and `docs/VALIDATION.md` before use.

**Selected weekend design:** Option B — delete/recreate EKS while retaining the VPC, EBS PostgreSQL volume, EBS snapshot, S3 logical backups, and Terraform remote state. Scheduled lifecycle is disabled by default.

**No AWS resources are created by this package.** Do not enable scheduled lifecycle until the manual recovery drill passes.
