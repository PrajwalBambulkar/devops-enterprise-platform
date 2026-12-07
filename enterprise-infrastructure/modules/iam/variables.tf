variable "name_prefix" {
  description = "Prefix for IAM resource names."
  type        = string
}

variable "github_owner" {
  description = "GitHub organization or username that owns the repository."
  type        = string

  validation {
    condition     = length(trimspace(var.github_owner)) > 0 && !strcontains(var.github_owner, "/")
    error_message = "github_owner must be a non-empty GitHub username or organization, without slashes."
  }
}

variable "github_repository" {
  description = "GitHub repository allowed to assume these roles."
  type        = string

  validation {
    condition     = length(trimspace(var.github_repository)) > 0 && !strcontains(var.github_repository, "/")
    error_message = "github_repository must be a non-empty repository name, without slashes."
  }
}

variable "plan_allowed_branches" {
  description = "Branches allowed to assume the Terraform plan role."
  type        = list(string)
  default     = ["main"]

  validation {
    condition     = length(var.plan_allowed_branches) > 0 && alltrue([for branch in var.plan_allowed_branches : length(trimspace(branch)) > 0])
    error_message = "At least one non-empty plan branch must be configured."
  }
}

variable "apply_environment" {
  description = "Protected GitHub Environment allowed to assume the apply role."
  type        = string
  default     = "aws-production"
}

variable "apply_policy_json" {
  description = "Optional custom IAM policy JSON for Terraform apply. Leave null until permissions are reviewed."
  type        = string
  default     = null
  nullable    = true

  validation {
    condition     = var.apply_policy_json == null ? true : can(jsondecode(var.apply_policy_json))
    error_message = "apply_policy_json must contain valid JSON."
  }
}
