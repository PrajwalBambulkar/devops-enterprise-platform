output "postgres_backup_bucket" {
  value = aws_s3_bucket.postgres_backup.bucket
}

output "postgres_backup_bucket_arn" {
  value = aws_s3_bucket.postgres_backup.arn
}

output "aws_account_id" {
  value = data.aws_caller_identity.current.account_id
}

output "aws_region" {
  value = var.aws_region
}
