variable "name" {
  type = string
}
variable "kubernetes_version" {
  type    = string
  default = "1.36"
}
variable "private_subnet_ids" {
  type = list(string)
}
variable "public_subnet_ids" {
  type = list(string)
}
variable "node_instance_types" {
  type    = list(string)
  default = ["t3.large"]
}
variable "node_desired_size" {
  type    = number
  default = 2
}
variable "node_min_size" {
  type    = number
  default = 2
}
variable "node_max_size" {
  type    = number
  default = 4
}
variable "node_disk_size" {
  type    = number
  default = 50
}
variable "endpoint_public_access" {
  type    = bool
  default = true
}
variable "endpoint_private_access" {
  type    = bool
  default = true
}
variable "public_access_cidrs" {
  type    = list(string)
  default = ["49.248.148.242/32"]

  validation {
    condition     = alltrue([for cidr in var.public_access_cidrs : cidr != "0.0.0.0/0"])
    error_message = "EKS public API access must not allow 0.0.0.0/0. Configure trusted public CIDRs."
  }
}
variable "cluster_log_types" {
  type    = list(string)
  default = ["api", "audit", "authenticator", "controllerManager", "scheduler"]
}
variable "tags" {
  type    = map(string)
  default = {}
}


variable "terraform_apply_role_arn" {
  description = "GitHub Actions Terraform apply role granted EKS cluster-admin access for lifecycle automation."
  type        = string
}

variable "kms_key_arn" {
  description = "Customer-managed KMS key ARN for EKS Kubernetes Secrets encryption."
  type        = string
}

variable "pgbackrest_bucket_name" {
  description = "Existing durable S3 bucket used by PostgreSQL pgBackRest."
  type        = string
}
variable "pgbackrest_kms_key_arn" {
  description = "Optional KMS key ARN if the repository bucket uses SSE-KMS; empty for SSE-S3."
  type        = string
  default     = ""
}
