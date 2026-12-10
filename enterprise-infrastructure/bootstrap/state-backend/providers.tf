provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = var.project_name
      ManagedBy = "Terraform"
      Purpose   = "TerraformState"
    }
  }
}

provider "aws" {
  alias  = "replica"
  region = var.replication_region

  default_tags {
    tags = {
      Project   = var.project_name
      ManagedBy = "Terraform"
      Purpose   = "TerraformStateDR"
    }
  }
}


