
# Customer-managed key for EKS secrets and PostgreSQL backup encryption.
resource "aws_kms_key" "platform_data" {
  description             = "RailShack platform data encryption"
  enable_key_rotation     = true
  deletion_window_in_days = 30

  tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "Terraform"
  }

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "EnableAccountIAMDelegation"
      Effect = "Allow"
      Principal = {
        AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
      }
      Action   = "kms:*"
      Resource = "*"
    }]
  })
}

resource "aws_kms_alias" "platform_data" {
  name          = "alias/${var.project_name}-${var.environment}-platform-data"
  target_key_id = aws_kms_key.platform_data.key_id
}

data "aws_caller_identity" "current" {}

module "vpc" {
  source               = "../../modules/vpc"
  name                 = "${var.project_name}-${var.environment}"
  vpc_cidr             = var.vpc_cidr
  availability_zones   = var.availability_zones
  public_subnet_cidrs  = var.public_subnet_cidrs
  private_subnet_cidrs = var.private_subnet_cidrs
  data_subnet_cidrs    = var.data_subnet_cidrs
  enable_nat_gateway   = var.enable_nat_gateway
  single_nat_gateway   = var.single_nat_gateway
}

module "github_actions_iam" {
  source                = "../../modules/iam"
  name_prefix           = "${var.project_name}-${var.environment}"
  github_owner          = var.github_owner
  github_repository     = var.github_repository
  plan_allowed_branches = var.github_plan_branches
  apply_environment     = var.github_apply_environment
  apply_policy_json     = var.terraform_apply_policy_json
}

# This bucket is deliberately outside module.eks. It survives weekend EKS deletion.
resource "aws_s3_bucket" "postgres_backups" {
  bucket        = "${var.project_name}-${var.environment}-postgres-backups-${data.aws_caller_identity.current.account_id}"
  force_destroy = false


  tags = {
    Name      = "${var.project_name}-${var.environment}-postgres-backups"
    DataClass = "critical"
  }
}

resource "aws_s3_bucket_versioning" "postgres_backups" {
  bucket = aws_s3_bucket.postgres_backups.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "postgres_backups" {
  bucket = aws_s3_bucket.postgres_backups.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.platform_data.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "postgres_backups" {
  bucket                  = aws_s3_bucket.postgres_backups.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "postgres_backups" {
  bucket = aws_s3_bucket.postgres_backups.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "postgres_backups" {
  bucket = aws_s3_bucket.postgres_backups.id
  rule {
    id     = "expire-old-backups"
    status = "Enabled"
    filter {
      prefix = "postgres/"
    }
    expiration {
      days = 365
    }
  }

  rule {
    id     = "abort-incomplete-multipart-uploads"
    status = "Enabled"
    filter {}
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  # Keep historical object versions bounded across all backup prefixes.
  rule {
    id     = "expire-noncurrent-versions"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration {
      noncurrent_days = 90
    }
  }
}

resource "aws_s3_bucket_policy" "postgres_backups" {
  bucket     = aws_s3_bucket.postgres_backups.id
  depends_on = [aws_s3_bucket_public_access_block.postgres_backups]
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.postgres_backups.arn, "${aws_s3_bucket.postgres_backups.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
}

module "eks" {
  count                    = var.enable_eks ? 1 : 0
  source                   = "../../modules/eks"
  name                     = "${var.project_name}-${var.environment}-eks"
  kubernetes_version       = var.eks_kubernetes_version
  private_subnet_ids       = module.vpc.private_subnet_ids
  public_subnet_ids        = module.vpc.public_subnet_ids
  node_instance_types      = var.eks_node_instance_types
  node_desired_size        = var.eks_node_desired_size
  node_min_size            = var.eks_node_min_size
  node_max_size            = var.eks_node_max_size
  node_disk_size           = var.eks_node_disk_size
  kms_key_arn              = aws_kms_key.platform_data.arn
  pgbackrest_bucket_name   = aws_s3_bucket.postgres_backups.bucket
  pgbackrest_kms_key_arn   = aws_kms_key.platform_data.arn
  public_access_cidrs      = var.eks_public_access_cidrs
  terraform_apply_role_arn = module.github_actions_iam.terraform_apply_role_arn
  tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}

resource "aws_s3_bucket_notification" "postgres_backups" {
  bucket      = aws_s3_bucket.postgres_backups.id
  eventbridge = true
}

# PostgreSQL access logging destination
resource "aws_s3_bucket" "postgres_access_logs" {
  #checkov:skip=CKV_AWS_145:S3 server access log destination must use SSE-S3; AWS does not support SSE-KMS default encryption here.
  #checkov:skip=CKV_AWS_144:Dedicated access-log destination retained in primary region; DR replication is not required.
  #checkov:skip=CKV_AWS_18:Dedicated access-log destination; self-logging would create a recursive logging chain.
  bucket = "${var.project_name}-${var.environment}-postgres-access-logs-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket_ownership_controls" "postgres_access_logs" {
  bucket = aws_s3_bucket.postgres_access_logs.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}



resource "aws_s3_bucket_public_access_block" "postgres_access_logs" {
  bucket                  = aws_s3_bucket.postgres_access_logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "postgres_access_logs" {
  bucket = aws_s3_bucket.postgres_access_logs.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "postgres_access_logs" {
  bucket = aws_s3_bucket.postgres_access_logs.id
  rule {
    id     = "expire-access-logs"
    status = "Enabled"
    filter {}
    expiration {
      days = 90
    }
  }

  rule {
    id     = "abort-incomplete-multipart-uploads"
    status = "Enabled"
    filter {}
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

resource "aws_s3_bucket_logging" "postgres_backups" {
  bucket        = aws_s3_bucket.postgres_backups.id
  target_bucket = aws_s3_bucket.postgres_access_logs.id
  target_prefix = "postgres-backups/"
}

# DR KMS key and bucket
resource "aws_kms_key" "platform_data_replica" {
  provider                = aws.replica
  description             = "Platform data DR encryption"
  enable_key_rotation     = true
  deletion_window_in_days = 30

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "EnableAccountIAMDelegation"
      Effect = "Allow"
      Principal = {
        AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
      }
      Action   = "kms:*"
      Resource = "*"
    }]
  })
}

resource "aws_s3_bucket" "postgres_backups_replica" {
  provider = aws.replica
  bucket   = "${var.project_name}-${var.environment}-postgres-backups-dr-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket_versioning" "postgres_backups_replica" {
  provider = aws.replica
  bucket   = aws_s3_bucket.postgres_backups_replica.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "postgres_backups_replica" {
  provider = aws.replica
  bucket   = aws_s3_bucket.postgres_backups_replica.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.platform_data_replica.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "postgres_backups_replica" {
  provider                = aws.replica
  bucket                  = aws_s3_bucket.postgres_backups_replica.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_iam_role" "postgres_replication" {
  name = "${var.project_name}-${var.environment}-postgres-replication"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "s3.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "postgres_replication" {
  name = "postgres-cross-region-replication"
  role = aws_iam_role.postgres_replication.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:GetReplicationConfiguration", "s3:ListBucket"]
        Resource = aws_s3_bucket.postgres_backups.arn
      },
      {
        Effect = "Allow"
        Action = [
          "s3:GetObjectVersionForReplication",
          "s3:GetObjectVersionAcl",
          "s3:GetObjectVersionTagging"
        ]
        Resource = "${aws_s3_bucket.postgres_backups.arn}/*"
      },
      {
        Effect   = "Allow"
        Action   = ["s3:ReplicateObject", "s3:ReplicateDelete", "s3:ReplicateTags"]
        Resource = "${aws_s3_bucket.postgres_backups_replica.arn}/*"
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Decrypt", "kms:DescribeKey"]
        Resource = aws_kms_key.platform_data.arn
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Encrypt", "kms:GenerateDataKey", "kms:DescribeKey"]
        Resource = aws_kms_key.platform_data_replica.arn
      }
    ]
  })
}

resource "aws_s3_bucket_replication_configuration" "postgres_backups" {
  bucket = aws_s3_bucket.postgres_backups.id
  role   = aws_iam_role.postgres_replication.arn
  depends_on = [
    aws_s3_bucket_versioning.postgres_backups,
    aws_s3_bucket_versioning.postgres_backups_replica
  ]

  rule {
    id     = "postgres-cross-region-replication"
    status = "Enabled"

    delete_marker_replication {
      status = "Disabled"
    }

    # Replicate pgBackRest (railshack/), logical dumps (postgres/), and lifecycle metadata.
    filter {}

    destination {
      bucket = aws_s3_bucket.postgres_backups_replica.arn
      encryption_configuration {
        replica_kms_key_id = aws_kms_key.platform_data_replica.arn
      }
    }

    source_selection_criteria {
      sse_kms_encrypted_objects {
        status = "Enabled"
      }
    }
  }
}

resource "aws_s3_bucket" "postgres_dr_access_logs" {
  #checkov:skip=CKV_AWS_145:S3 server access log destination must use SSE-S3; AWS does not support SSE-KMS default encryption here.
  #checkov:skip=CKV_AWS_144:Dedicated DR access-log destination; replication of the log destination is not required.
  #checkov:skip=CKV_AWS_18:Dedicated DR access-log destination; self-logging would create a recursive logging chain.
  provider = aws.replica
  bucket   = "${var.project_name}-${var.environment}-postgres-dr-access-logs-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket_public_access_block" "postgres_dr_access_logs" {
  provider                = aws.replica
  bucket                  = aws_s3_bucket.postgres_dr_access_logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "postgres_dr_access_logs" {
  provider = aws.replica
  bucket   = aws_s3_bucket.postgres_dr_access_logs.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}



resource "aws_s3_bucket_server_side_encryption_configuration" "postgres_dr_access_logs" {
  provider = aws.replica
  bucket   = aws_s3_bucket.postgres_dr_access_logs.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_logging" "postgres_backups_replica" {
  provider      = aws.replica
  bucket        = aws_s3_bucket.postgres_backups_replica.id
  target_bucket = aws_s3_bucket.postgres_dr_access_logs.id
  target_prefix = "postgres-backups-replica/"
}

resource "aws_s3_bucket_notification" "postgres_backups_replica" {
  provider    = aws.replica
  bucket      = aws_s3_bucket.postgres_backups_replica.id
  eventbridge = true
}

resource "aws_s3_bucket_notification" "postgres_access_logs" {
  bucket      = aws_s3_bucket.postgres_access_logs.id
  eventbridge = true
}

resource "aws_s3_bucket_notification" "postgres_dr_access_logs" {
  provider    = aws.replica
  bucket      = aws_s3_bucket.postgres_dr_access_logs.id
  eventbridge = true
}

resource "aws_s3_bucket_policy" "postgres_access_logs" {
  bucket = aws_s3_bucket.postgres_access_logs.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "AllowS3ServerAccessLogging"
      Effect = "Allow"
      Principal = {
        Service = "logging.s3.amazonaws.com"
      }
      Action   = "s3:PutObject"
      Resource = "${aws_s3_bucket.postgres_access_logs.arn}/*"
      Condition = {
        ArnLike = {
          "aws:SourceArn" = aws_s3_bucket.postgres_backups.arn
        }
        StringEquals = {
          "aws:SourceAccount" = data.aws_caller_identity.current.account_id
        }
      }
    }]
  })
}

resource "aws_s3_bucket_policy" "postgres_dr_access_logs" {
  provider = aws.replica
  bucket   = aws_s3_bucket.postgres_dr_access_logs.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "AllowS3ServerAccessLogging"
      Effect = "Allow"
      Principal = {
        Service = "logging.s3.amazonaws.com"
      }
      Action   = "s3:PutObject"
      Resource = "${aws_s3_bucket.postgres_dr_access_logs.arn}/*"
      Condition = {
        ArnLike = {
          "aws:SourceArn" = aws_s3_bucket.postgres_backups_replica.arn
        }
        StringEquals = {
          "aws:SourceAccount" = data.aws_caller_identity.current.account_id
        }
      }
    }]
  })
}

resource "aws_s3_bucket_versioning" "postgres_access_logs" {
  bucket = aws_s3_bucket.postgres_access_logs.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_versioning" "postgres_dr_access_logs" {
  provider = aws.replica
  bucket   = aws_s3_bucket.postgres_dr_access_logs.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "postgres_backups_replica" {
  provider = aws.replica
  bucket   = aws_s3_bucket.postgres_backups_replica.id

  rule {
    id     = "abort-incomplete-multipart-uploads"
    status = "Enabled"
    filter {}
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "postgres_dr_access_logs" {
  provider = aws.replica
  bucket   = aws_s3_bucket.postgres_dr_access_logs.id

  rule {
    id     = "abort-incomplete-multipart-uploads"
    status = "Enabled"
    filter {}
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}
