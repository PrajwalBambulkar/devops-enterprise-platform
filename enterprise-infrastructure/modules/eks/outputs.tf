output "cluster_name" { value = aws_eks_cluster.this.name }
output "cluster_endpoint" { value = aws_eks_cluster.this.endpoint }
output "cluster_certificate_authority_data" { value = aws_eks_cluster.this.certificate_authority[0].data }
output "cluster_oidc_issuer" { value = aws_eks_cluster.this.identity[0].oidc[0].issuer }
output "node_role_arn" { value = aws_iam_role.nodes.arn }
output "ebs_csi_role_arn" { value = aws_iam_role.ebs_csi.arn }

output "alb_controller_role_arn" { value = aws_iam_role.alb_controller.arn }

output "pgbackrest_role_arn" {
  description = "IRSA role for PostgreSQL pgBackRest S3 backups."
  value       = aws_iam_role.pgbackrest.arn
}
