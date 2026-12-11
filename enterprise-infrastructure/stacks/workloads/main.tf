resource "kubernetes_storage_class_v1" "gp3_retain" {
  metadata {
    name = var.postgres_storage_class
  }

  storage_provisioner    = "ebs.csi.aws.com"
  reclaim_policy         = "Retain"
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = true

  parameters = {
    type      = "gp3"
    encrypted = "true"
    fsType    = "ext4"
  }
}

# Static re-import is enabled only on Monday after the old cluster was deleted.
resource "kubernetes_persistent_volume_v1" "postgres_retained" {
  count = var.postgres_ebs_volume_id == "" ? 0 : 1

  metadata {
    name = "railshack-postgresql-retained"
  }

  spec {
    capacity = {
      storage = var.postgres_storage_size
    }
    access_modes                     = ["ReadWriteOnce"]
    persistent_volume_reclaim_policy = "Retain"
    storage_class_name               = var.postgres_storage_class
    volume_mode                      = "Filesystem"

    claim_ref {
      namespace = "data"
      name      = "postgresql-data-postgresql-0"
    }

    node_affinity {
      required {
        node_selector_term {
          match_expressions {
            key      = "topology.kubernetes.io/zone"
            operator = "In"
            values   = [var.postgres_ebs_volume_az]
          }
        }
      }
    }

    persistent_volume_source {
      csi {
        driver        = "ebs.csi.aws.com"
        volume_handle = var.postgres_ebs_volume_id
        fs_type       = "ext4"
      }
    }
  }

  depends_on = [kubernetes_storage_class_v1.gp3_retain]
}

resource "helm_release" "aws_load_balancer_controller" {
  name       = "aws-load-balancer-controller"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = "1.13.3"
  namespace  = "kube-system"

  set = [
    { name = "clusterName", value = var.eks_cluster_name },
    { name = "region", value = var.aws_region },
    { name = "vpcId", value = data.aws_eks_cluster.this.vpc_config[0].vpc_id },
    { name = "serviceAccount.create", value = "true" },
    { name = "serviceAccount.name", value = "aws-load-balancer-controller" },
    { name = "serviceAccount.annotations.eks\\.amazonaws\\.com/role-arn", value = var.alb_controller_role_arn }
  ]
}

resource "helm_release" "argocd" {
  name             = "argocd"
  chart            = "../../charts/vendor/argo-cd"
  namespace        = "argocd"
  create_namespace = true

  values = [
    file("${path.module}/../../../enterprise-gitops/argocd/helm/values.yaml"),
    yamlencode({
      server = {
        service = { type = "ClusterIP" }
      }
      configs = {
        params = { "server.insecure" = true }
      }
    })
  ]
}

resource "helm_release" "postgresql" {
  name             = "railshack-postgresql"
  chart            = "../../charts/postgresql"
  namespace        = "data"
  create_namespace = true
  timeout          = 900
  wait             = true

  values = [yamlencode({
    storageClass   = var.postgres_storage_class
    storageSize    = var.postgres_storage_size
    image          = { repository = "prajwalbambulkar/railshack-postgres-pgbackrest", tag = "16.6", pullPolicy = "IfNotPresent" }
    pgbackrest     = { enabled = true, stanza = "railshack", bucket = var.pgbackrest_bucket_name, region = var.aws_region, path = "/railshack", retentionFull = 2, retentionDiff = 7 }
    serviceAccount = { name = "postgresql", roleArn = var.pgbackrest_role_arn }
    resources = {
      requests = { cpu = "250m", memory = "512Mi" }
      limits   = { cpu = "1", memory = "2Gi" }
    }
  })]

  set_sensitive = [
    { name = "postgresPassword", value = var.postgres_password }
  ]

  depends_on = [
    kubernetes_storage_class_v1.gp3_retain,
    kubernetes_persistent_volume_v1.postgres_retained
  ]
}
# Application namespace for RailShack microservices


resource "kubernetes_namespace_v1" "railshack" {
  metadata {
    name = "railshack"
  }
}

resource "kubernetes_secret_v1" "railshack_auth" {
  metadata {
    name      = "railshack-auth"
    namespace = kubernetes_namespace_v1.railshack.metadata[0].name
  }

  type = "Opaque"

  data = {
    AUTH_SECRET = var.auth_secret
  }
}
# Copy PostgreSQL credentials into the application namespace.
# Kubernetes Secrets cannot be referenced across namespaces.
resource "kubernetes_secret_v1" "railshack_postgresql_auth" {
  metadata {
    name      = "postgresql-auth"
    namespace = kubernetes_namespace_v1.railshack.metadata[0].name
  }

  type = "Opaque"

  data = {
    "postgres-password" = var.postgres_password
  }

  depends_on = [
    helm_release.postgresql
  ]
}

resource "helm_release" "redis" {
  name             = "railshack-redis"
  chart            = "../../charts/redis"
  namespace        = "cache"
  create_namespace = true
  timeout          = 600
  wait             = true


}

resource "helm_release" "kyverno" {
  count            = var.enable_security_stack ? 1 : 0
  name             = "kyverno"
  repository       = "https://kyverno.github.io/kyverno/"
  chart            = "kyverno"
  version          = "3.10.0"
  namespace        = "kyverno"
  create_namespace = true
  wait             = true
  timeout          = 900
}

resource "helm_release" "kyverno_policies" {
  count            = var.enable_security_stack ? 1 : 0
  name             = "railshack-kyverno-policies"
  chart            = "../../charts/kyverno-policies"
  namespace        = "kyverno"
  create_namespace = false
  wait             = true
  depends_on       = [helm_release.kyverno]
}

resource "helm_release" "falco" {
  count            = var.enable_security_stack ? 1 : 0
  name             = "falco"
  chart            = "../../charts/vendor/falco"
  namespace        = "falco"
  create_namespace = true
  wait             = true
  timeout          = 900

  values = [
    yamlencode({
      tty = true
      driver = {
        kind = "modern_ebpf"
        loader = {
          enabled = false
        }
      }
    })
  ]
}

resource "helm_release" "trivy_operator" {
  count            = var.enable_security_stack ? 1 : 0
  name             = "trivy-operator"
  repository       = "https://aquasecurity.github.io/helm-charts/"
  chart            = "trivy-operator"
  version          = "0.38.1"
  namespace        = "trivy-system"
  create_namespace = true
  wait             = true
  timeout          = 900
}

resource "helm_release" "kube_prometheus_stack" {
  count            = var.enable_monitoring ? 1 : 0
  name             = "kube-prometheus-stack"
  repository       = "https://prometheus-community.github.io/helm-charts"
  chart            = "kube-prometheus-stack"
  version          = "93.6.1"
  namespace        = "monitoring"
  create_namespace = true
  wait             = true
  timeout          = 1200

  set_sensitive = [
    { name = "grafana.adminPassword", value = var.grafana_admin_password }
  ]

  values = [yamlencode({
    grafana      = { persistence = { enabled = false }, service = { type = "ClusterIP" } }
    prometheus   = { prometheusSpec = { retention = "7d", storageSpec = {} } }
    alertmanager = { enabled = true }
  })]
}
