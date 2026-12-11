variable "aws_region" {
  description = "AWS region where foundation infrastructure will be deployed."
  type        = string
}

variable "project_name" {
  description = "Project identifier used for resource naming and tagging."
  type        = string
  default     = "railshack"
}

variable "environment" {
  description = "Deployment environment."
  type        = string
  default     = "primary"
}

variable "vpc_cidr" {
  description = "CIDR range for the VPC."
  type        = string
}

variable "availability_zones" {
  description = "Availability Zones used by the VPC. Use at least two."
  type        = list(string)

  validation {
    condition     = length(var.availability_zones) >= 2
    error_message = "At least two Availability Zones are required."
  }
}

variable "public_subnet_cidrs" {
  description = "One public subnet CIDR per Availability Zone."
  type        = list(string)
}

variable "private_subnet_cidrs" {
  description = "One private subnet CIDR per Availability Zone."
  type        = list(string)
}

variable "data_subnet_cidrs" {
  description = "One isolated data subnet CIDR per Availability Zone."
  type        = list(string)
}

variable "enable_nat_gateway" {
  description = "Whether to create NAT Gateway resources for private subnet egress."
  type        = bool
  default     = false
}

variable "single_nat_gateway" {
  description = "Use one NAT Gateway for all private subnets instead of one per AZ."
  type        = bool
  default     = true
}

variable "github_owner" {
  description = "GitHub username or organization owning the infrastructure repository."
  type        = string

  validation {
    condition     = length(trimspace(var.github_owner)) > 0 && !strcontains(var.github_owner, "/")
    error_message = "github_owner must be a non-empty GitHub username or organization, without slashes."
  }
}

variable "github_repository" {
  description = "GitHub infrastructure repository name."
  type        = string

  validation {
    condition     = length(trimspace(var.github_repository)) > 0 && !strcontains(var.github_repository, "/")
    error_message = "github_repository must be a non-empty repository name, without slashes."
  }
}

variable "github_plan_branches" {
  description = "Branches allowed to run Terraform plan."
  type        = list(string)
  default     = ["main"]
}

variable "github_apply_environment" {
  description = "Protected GitHub Environment for Terraform apply."
  type        = string
  default     = "aws-production"
}

variable "terraform_apply_policy_json" {
  description = "Reviewed custom IAM policy for Terraform apply. Null means no apply permissions are attached yet."
  type        = string
  default     = null
  nullable    = true
}

variable "enable_eks" {
  description = "Create the EKS cluster and cluster-scoped IAM resources. Set false only for the approved weekend teardown workflow."
  type        = bool
  default     = true
}

variable "eks_kubernetes_version" {
  description = "EKS Kubernetes minor version. 1.36 is one minor behind 1.37 as of 2026-11-26."
  type        = string
  default     = "1.36"
}
variable "eks_node_instance_types" {
  description = "EC2 instance types for the EKS managed node group."
  type        = list(string)
  default     = ["c7i-flex.large"]
}
variable "eks_node_desired_size" {
  type    = number
  default = 2
}
variable "eks_node_min_size" {
  type    = number
  default = 2
}
variable "eks_node_max_size" {
  type    = number
  default = 4
}
variable "eks_node_disk_size" {
  type    = number
  default = 50
}
variable "eks_public_access_cidrs" {
  description = "CIDRs allowed to reach the public Kubernetes API endpoint. Restrict to your office/home public IP /32."
  type        = list(string)
  default     = ["49.248.148.242/32"]
}

variable "replication_region" {
  description = "Disaster recovery region"
  type        = string
  default     = "us-west-2"
}

