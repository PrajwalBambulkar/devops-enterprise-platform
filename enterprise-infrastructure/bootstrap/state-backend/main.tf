data "aws_caller_identity" "current" {}


resource "aws_kms_key" "terraform_state" {
  description             = "KMS key for RailShack Terraform state encryption"
  enable_key_rotation     = true
  deletion_window_in_days = 30

  tags = {
    Name = "${var.project_name}-terraform-state-key"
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

resource "aws_kms_alias" "terraform_state" {
  name          = "alias/${var.project_name}-terraform-state"
  target_key_id = aws_kms_key.terraform_state.key_id
}

resource "random_id" "bucket_suffix" {
  byte_length = 4
}

locals {
  bucket_name = "${var.project_name}-terraform-state-${random_id.bucket_suffix.hex}"
}

resource "aws_s3_bucket" "terraform_state" {
  bucket        = local.bucket_name
  force_destroy = false

  lifecycle {
    prevent_destroy = true
  }

  tags = {
    Name = local.bucket_name
  }
}

resource "aws_s3_bucket_versioning" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.terraform_state.arn
    }

  }
}

resource "aws_s3_bucket_public_access_block" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Deny requests that do not use HTTPS.
resource "aws_s3_bucket_policy" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  depends_on = [
    aws_s3_bucket_public_access_block.terraform_state
  ]

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.terraform_state.arn,
          "${aws_s3_bucket.terraform_state.arn}/*"
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      }
    ]
  })
}

resource "aws_s3_bucket_lifecycle_configuration" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  rule {
    id     = "abort-incomplete-multipart-uploads"
    status = "Enabled"

    filter {}

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}


resource "aws_s3_bucket_notification" "terraform_state" {
  bucket      = aws_s3_bucket.terraform_state.id
  eventbridge = true
}

# DR KMS key
resource "aws_kms_key" "terraform_state_replica" {
  provider                = aws.replica
  description             = "Terraform state DR encryption"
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

resource "aws_s3_bucket" "terraform_state_replica" {
  provider = aws.replica
  bucket   = "${local.bucket_name}-dr-${var.replication_region}"
}

resource "aws_s3_bucket_versioning" "terraform_state_replica" {
  provider = aws.replica
  bucket   = aws_s3_bucket.terraform_state_replica.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "terraform_state_replica" {
  provider = aws.replica
  bucket   = aws_s3_bucket.terraform_state_replica.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.terraform_state_replica.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "terraform_state_replica" {
  provider                = aws.replica
  bucket                  = aws_s3_bucket.terraform_state_replica.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Access log destination. BucketOwnerPreferred permits the logging ACL.
resource "aws_s3_bucket" "terraform_state_access_logs" {
  #checkov:skip=CKV_AWS_145:S3 server access log destination must use SSE-S3; AWS does not support SSE-KMS default encryption here.
  #checkov:skip=CKV_AWS_144:Dedicated access-log destination retained in primary region; DR replication is not required.
  #checkov:skip=CKV_AWS_18:Dedicated access-log destination; self-logging would create a recursive logging chain.
  bucket = "${local.bucket_name}-access-logs"
}

resource "aws_s3_bucket_ownership_controls" "terraform_state_access_logs" {
  bucket = aws_s3_bucket.terraform_state_access_logs.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}



resource "aws_s3_bucket_public_access_block" "terraform_state_access_logs" {
  bucket                  = aws_s3_bucket.terraform_state_access_logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "terraform_state_access_logs" {
  bucket = aws_s3_bucket.terraform_state_access_logs.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "terraform_state_access_logs" {
  bucket = aws_s3_bucket.terraform_state_access_logs.id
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

resource "aws_s3_bucket_logging" "terraform_state" {
  bucket        = aws_s3_bucket.terraform_state.id
  target_bucket = aws_s3_bucket.terraform_state_access_logs.id
  target_prefix = "terraform-state/"
}

resource "aws_iam_role" "terraform_state_replication" {
  name = "${var.project_name}-terraform-state-replication"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "s3.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "terraform_state_replication" {
  name = "terraform-state-cross-region-replication"
  role = aws_iam_role.terraform_state_replication.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:GetReplicationConfiguration", "s3:ListBucket"]
        Resource = aws_s3_bucket.terraform_state.arn
      },
      {
        Effect = "Allow"
        Action = [
          "s3:GetObjectVersionForReplication",
          "s3:GetObjectVersionAcl",
          "s3:GetObjectVersionTagging"
        ]
        Resource = "${aws_s3_bucket.terraform_state.arn}/*"
      },
      {
        Effect   = "Allow"
        Action   = ["s3:ReplicateObject", "s3:ReplicateDelete", "s3:ReplicateTags"]
        Resource = "${aws_s3_bucket.terraform_state_replica.arn}/*"
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Decrypt", "kms:DescribeKey"]
        Resource = aws_kms_key.terraform_state.arn
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Encrypt", "kms:GenerateDataKey", "kms:DescribeKey"]
        Resource = aws_kms_key.terraform_state_replica.arn
      }
    ]
  })
}

resource "aws_s3_bucket_replication_configuration" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id
  role   = aws_iam_role.terraform_state_replication.arn
  depends_on = [
    aws_s3_bucket_versioning.terraform_state,
    aws_s3_bucket_versioning.terraform_state_replica
  ]

  rule {
    id     = "terraform-state-cross-region"
    status = "Enabled"

    delete_marker_replication {
      status = "Disabled"
    }

    filter {}

    destination {
      bucket = aws_s3_bucket.terraform_state_replica.arn
      encryption_configuration {
        replica_kms_key_id = aws_kms_key.terraform_state_replica.arn
      }
    }

    source_selection_criteria {
      sse_kms_encrypted_objects {
        status = "Enabled"
      }
    }
  }
}

resource "aws_s3_bucket" "terraform_state_dr_access_logs" {
  #checkov:skip=CKV_AWS_145:S3 server access log destination must use SSE-S3; AWS does not support SSE-KMS default encryption here.
  #checkov:skip=CKV_AWS_144:Dedicated DR access-log destination; replication of the log destination is not required.
  #checkov:skip=CKV_AWS_18:Dedicated DR access-log destination; self-logging would create a recursive logging chain.
  provider = aws.replica
  bucket   = "${local.bucket_name}-dr-access-logs"
}

resource "aws_s3_bucket_public_access_block" "terraform_state_dr_access_logs" {
  provider                = aws.replica
  bucket                  = aws_s3_bucket.terraform_state_dr_access_logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "terraform_state_dr_access_logs" {
  provider = aws.replica
  bucket   = aws_s3_bucket.terraform_state_dr_access_logs.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}



resource "aws_s3_bucket_server_side_encryption_configuration" "terraform_state_dr_access_logs" {
  provider = aws.replica
  bucket   = aws_s3_bucket.terraform_state_dr_access_logs.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_logging" "terraform_state_replica" {
  provider      = aws.replica
  bucket        = aws_s3_bucket.terraform_state_replica.id
  target_bucket = aws_s3_bucket.terraform_state_dr_access_logs.id
  target_prefix = "terraform-state-replica/"
}

resource "aws_s3_bucket_notification" "terraform_state_replica" {
  provider    = aws.replica
  bucket      = aws_s3_bucket.terraform_state_replica.id
  eventbridge = true
}

resource "aws_s3_bucket_notification" "terraform_state_access_logs" {
  bucket      = aws_s3_bucket.terraform_state_access_logs.id
  eventbridge = true
}

resource "aws_s3_bucket_notification" "terraform_state_dr_access_logs" {
  provider    = aws.replica
  bucket      = aws_s3_bucket.terraform_state_dr_access_logs.id
  eventbridge = true
}

resource "aws_s3_bucket_policy" "terraform_state_access_logs" {
  bucket = aws_s3_bucket.terraform_state_access_logs.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "AllowS3ServerAccessLogging"
      Effect = "Allow"
      Principal = {
        Service = "logging.s3.amazonaws.com"
      }
      Action   = "s3:PutObject"
      Resource = "${aws_s3_bucket.terraform_state_access_logs.arn}/*"
      Condition = {
        ArnLike = {
          "aws:SourceArn" = aws_s3_bucket.terraform_state.arn
        }
        StringEquals = {
          "aws:SourceAccount" = data.aws_caller_identity.current.account_id
        }
      }
    }]
  })
}

resource "aws_s3_bucket_policy" "terraform_state_dr_access_logs" {
  provider = aws.replica
  bucket   = aws_s3_bucket.terraform_state_dr_access_logs.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "AllowS3ServerAccessLogging"
      Effect = "Allow"
      Principal = {
        Service = "logging.s3.amazonaws.com"
      }
      Action   = "s3:PutObject"
      Resource = "${aws_s3_bucket.terraform_state_dr_access_logs.arn}/*"
      Condition = {
        ArnLike = {
          "aws:SourceArn" = aws_s3_bucket.terraform_state_replica.arn
        }
        StringEquals = {
          "aws:SourceAccount" = data.aws_caller_identity.current.account_id
        }
      }
    }]
  })
}

resource "aws_s3_bucket_versioning" "terraform_state_access_logs" {
  bucket = aws_s3_bucket.terraform_state_access_logs.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_versioning" "terraform_state_dr_access_logs" {
  provider = aws.replica
  bucket   = aws_s3_bucket.terraform_state_dr_access_logs.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "terraform_state_replica" {
  provider = aws.replica
  bucket   = aws_s3_bucket.terraform_state_replica.id

  rule {
    id     = "abort-incomplete-multipart-uploads"
    status = "Enabled"
    filter {}
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "terraform_state_dr_access_logs" {
  provider = aws.replica
  bucket   = aws_s3_bucket.terraform_state_dr_access_logs.id

  rule {
    id     = "abort-incomplete-multipart-uploads"
    status = "Enabled"
    filter {}
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}
