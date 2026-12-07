locals {
  github_oidc_url = "token.actions.githubusercontent.com"

  plan_subjects = [
    for branch in var.plan_allowed_branches :
    "repo:${var.github_owner}/${var.github_repository}:ref:refs/heads/${branch}"
  ]

  apply_subject = "repo:${var.github_owner}/${var.github_repository}:environment:${var.apply_environment}"
}

# GitHub Actions OIDC identity provider
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://${local.github_oidc_url}"
  client_id_list = ["sts.amazonaws.com"]

  tags = {
    Name      = "${var.name_prefix}-github-oidc"
    ManagedBy = "Terraform"
  }
}

# Terraform plan role: branch-restricted, read-only access
resource "aws_iam_role" "terraform_plan" {
  name = "${var.name_prefix}-terraform-plan"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${local.github_oidc_url}:aud" = "sts.amazonaws.com"
          }
          StringLike = {
            "${local.github_oidc_url}:sub" = local.plan_subjects
          }
        }
      }
    ]
  })

  tags = {
    Name      = "${var.name_prefix}-terraform-plan"
    ManagedBy = "Terraform"
  }
}

resource "aws_iam_role_policy_attachment" "terraform_plan_readonly" {
  role       = aws_iam_role.terraform_plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

# Terraform apply role: only the protected GitHub Environment can assume it.
resource "aws_iam_role" "terraform_apply" {
  name = "${var.name_prefix}-terraform-apply"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${local.github_oidc_url}:aud" = "sts.amazonaws.com"
            "${local.github_oidc_url}:sub" = local.apply_subject
          }
        }
      }
    ]
  })

  tags = {
    Name      = "${var.name_prefix}-terraform-apply"
    ManagedBy = "Terraform"
  }
}

# Attach apply permissions only after a reviewed policy is supplied.
resource "aws_iam_policy" "terraform_apply" {
  count = var.apply_policy_json == null ? 0 : 1

  name        = "${var.name_prefix}-terraform-apply"
  description = "Custom permissions for Terraform apply through GitHub Actions."
  policy      = var.apply_policy_json
}

resource "aws_iam_role_policy_attachment" "terraform_apply" {
  count = var.apply_policy_json == null ? 0 : 1

  role       = aws_iam_role.terraform_apply.name
  policy_arn = aws_iam_policy.terraform_apply[0].arn
}


# Terraform's native S3 lockfile needs write/delete permissions even for plan-only runs.
# Scope is limited to this project's state bucket prefix and lockfile objects.
resource "aws_iam_role_policy" "terraform_plan_state_lockfile" {
  name = "${var.name_prefix}-terraform-plan-state-lockfile"
  role = aws_iam_role.terraform_plan.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
      Resource = "arn:aws:s3:::railshack-terraform-state-*/*.tflock"
    }]
  })
}
