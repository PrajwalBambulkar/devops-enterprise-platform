provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = var.project_name
      Environment = var.environment
      ManagedBy   = "Terraform"
      Stack       = "foundation"
    }
  }
}

provider "aws" {
  alias  = "replica"
  region = var.replication_region
}
