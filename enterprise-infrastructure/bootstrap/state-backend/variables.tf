variable "aws_region" {
  description = "AWS region for the Terraform state bucket."
  type        = string
}

variable "project_name" {
  description = "Short project name used in the bucket name."
  type        = string
  default     = "railshack"
}

variable "replication_region" {
  description = "Disaster recovery region for Terraform state."
  type        = string
  default     = "us-west-2"
}


