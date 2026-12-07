output "eks_cluster_name" { value = var.eks_cluster_name }
output "postgres_namespace" { value = "data" }
output "postgres_statefulset_name" { value = "postgresql" }
output "postgres_pvc_name" { value = "postgresql-data-postgresql-0" }
output "redis_namespace" { value = "cache" }
output "argocd_namespace" { value = "argocd" }
output "monitoring_namespace" { value = var.enable_monitoring ? "monitoring" : null }
