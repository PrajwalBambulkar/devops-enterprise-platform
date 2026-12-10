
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
    noncurrent_version_expiration {
      noncurrent_days = 90
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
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
  public_access_cidrs      = var.eks_public_access_cidrs
  terraform_apply_role_arn = module.github_actions_iam.terraform_apply_role_arn
  tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}
