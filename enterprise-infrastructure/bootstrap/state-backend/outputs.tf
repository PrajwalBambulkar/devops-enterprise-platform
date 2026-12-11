output "state_bucket_name" {
  description = "S3 bucket name for Terraform remote state."
  value       = aws_s3_bucket.terraform_state.id
}

output "state_bucket_arn" {
  description = "S3 bucket ARN."
  value       = aws_s3_bucket.terraform_state.arn
}

output "state_bucket_region" {
  description = "AWS region of the state bucket."
  value       = var.aws_region
}

output "state_kms_key_arn" {
  description = "Customer-managed KMS key ARN used to encrypt Terraform state objects."
  value       = aws_kms_key.terraform_state.arn
}
