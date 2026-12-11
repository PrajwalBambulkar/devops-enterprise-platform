output "vpc_id" {
  description = "ID of the created VPC."
  value       = module.vpc.vpc_id
}
output "public_subnet_ids" {
  description = "IDs of public subnets."
  value       = module.vpc.public_subnet_ids
}
output "private_subnet_ids" {
  description = "IDs of private subnets."
  value       = module.vpc.private_subnet_ids
}
output "data_subnet_ids" {
  description = "IDs of isolated data subnets."
  value       = module.vpc.data_subnet_ids
}
output "nat_gateway_ids" {
  description = "IDs of NAT Gateways, if enabled."
  value       = module.vpc.nat_gateway_ids
}
output "github_oidc_provider_arn" {
  description = "GitHub Actions OIDC provider ARN."
  value       = module.github_actions_iam.github_oidc_provider_arn
}
output "terraform_plan_role_arn" {
  description = "Terraform plan IAM role ARN."
  value       = module.github_actions_iam.terraform_plan_role_arn
}
output "terraform_apply_role_arn" {
  description = "Terraform apply IAM role ARN."
  value       = module.github_actions_iam.terraform_apply_role_arn
}
output "postgres_backup_bucket_name" {
  description = "Durable PostgreSQL backup and lifecycle metadata bucket. Not destroyed with EKS."
  value       = aws_s3_bucket.postgres_backups.id
}
output "postgres_backup_bucket_arn" {
  description = "Durable PostgreSQL backup bucket ARN."
  value       = aws_s3_bucket.postgres_backups.arn
}
output "eks_enabled" {
  description = "Whether EKS is currently provisioned by this stack."
  value       = var.enable_eks
}
output "eks_cluster_name" {
  value = try(module.eks[0].cluster_name, null)
}
output "eks_cluster_endpoint" {
  value = try(module.eks[0].cluster_endpoint, null)
}
output "eks_cluster_oidc_issuer" {
  value = try(module.eks[0].cluster_oidc_issuer, null)
}
output "eks_node_role_arn" {
  value = try(module.eks[0].node_role_arn, null)
}
output "eks_ebs_csi_role_arn" {
  value = try(module.eks[0].ebs_csi_role_arn, null)
}
output "alb_controller_role_arn" {
  value = try(module.eks[0].alb_controller_role_arn, null)
}

output "pgbackrest_role_arn" {
  description = "PostgreSQL pgBackRest IRSA role ARN."
  value       = try(module.eks[0].pgbackrest_role_arn, null)
}

output "postgres_backup_kms_key_arn" {
  description = "Customer-managed KMS key used by the primary PostgreSQL backup bucket."
  value       = aws_kms_key.platform_data.arn
}

output "postgres_backup_replica_bucket_name" {
  description = "Cross-region replica bucket for all PostgreSQL backup objects."
  value       = aws_s3_bucket.postgres_backups_replica.id
}
