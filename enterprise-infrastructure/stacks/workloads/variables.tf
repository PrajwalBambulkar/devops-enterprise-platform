variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "environment" {
  type    = string
  default = "primary"
}

variable "eks_cluster_name" {
  description = "Existing EKS cluster created by foundation."
  type        = string
}

variable "postgres_password" {
  description = "Strong PostgreSQL password supplied through an uncommitted tfvars file or CI secret."
  type        = string
  sensitive   = true
}



variable "grafana_admin_password" {
  description = "Grafana admin password supplied through CI secret."
  type        = string
  sensitive   = true
}

variable "postgres_storage_size" {
  type    = string
  default = "20Gi"
}

variable "postgres_storage_class" {
  type    = string
  default = "gp3-retain"
}

variable "postgres_ebs_volume_id" {
  description = "Existing EBS volume ID to statically rebind after EKS recreation. Empty on first deployment."
  type        = string
  default     = ""
}

variable "postgres_ebs_volume_az" {
  description = "AZ of retained EBS volume; required when postgres_ebs_volume_id is set."
  type        = string
  default     = ""

  validation {
    condition     = var.postgres_ebs_volume_id == "" || length(trimspace(var.postgres_ebs_volume_az)) > 0
    error_message = "postgres_ebs_volume_az is required when postgres_ebs_volume_id is set."
  }
}

variable "alb_controller_role_arn" {
  description = "IRSA role output from foundation."
  type        = string
}

variable "enable_security_stack" {
  type    = bool
  default = true
}

variable "enable_monitoring" {
  type    = bool
  default = true
}

