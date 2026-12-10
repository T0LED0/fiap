locals {
  oidc_url   = "https://token.actions.githubusercontent.com"
  enabled    = var.enable_github_oidc && var.lab_role_arn == "" && var.github_repository != ""
  repo_parts = split("/", var.github_repository)
  repo_owner = length(local.repo_parts) == 2 ? local.repo_parts[0] : ""
  repo_name  = length(local.repo_parts) == 2 ? local.repo_parts[1] : ""

  # Suporta tanto o formato classico (repo:owner/repo:...) quanto o formato com
  # IDs imutaveis do GitHub OIDC (repo:owner@<id>/repo@<id>:...). O caractere '@'
  # nao e permitido em nomes de usuario ou repositorio do GitHub, mantendo o escopo estrito.
  allowed_subjects = length(local.repo_parts) == 2 ? [
    "repo:${local.repo_owner}/${local.repo_name}:ref:refs/heads/${var.github_branch}",
    "repo:${local.repo_owner}@*/${local.repo_name}@*:ref:refs/heads/${var.github_branch}",
    "repo:${local.repo_owner}/${local.repo_name}:pull_request",
    "repo:${local.repo_owner}@*/${local.repo_name}@*:pull_request"
  ] : []

  oidc_provider_arn = local.enabled ? (
    var.create_oidc_provider
    ? aws_iam_openid_connect_provider.github[0].arn
    : data.aws_iam_openid_connect_provider.existing[0].arn
  ) : ""
}

data "tls_certificate" "github" {
  count = local.enabled && var.create_oidc_provider ? 1 : 0
  url   = local.oidc_url
}

resource "aws_iam_openid_connect_provider" "github" {
  count           = local.enabled && var.create_oidc_provider ? 1 : 0
  url             = local.oidc_url
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = [data.tls_certificate.github[0].certificates[0].sha1_fingerprint]

  tags = {
    Name        = "${var.project_name}-${var.environment}-github-oidc"
    Environment = var.environment
    Project     = var.project_name
  }
}

data "aws_iam_openid_connect_provider" "existing" {
  count = local.enabled && !var.create_oidc_provider ? 1 : 0
  url   = local.oidc_url
}

resource "aws_iam_role" "github_actions_ecr" {
  count = local.enabled ? 1 : 0
  name  = "${var.project_name}-${var.environment}-github-actions-ecr-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = local.oidc_provider_arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          }
          StringLike = {
            "token.actions.githubusercontent.com:sub" = local.allowed_subjects
          }
        }
      }
    ]
  })

  tags = {
    Name        = "${var.project_name}-${var.environment}-github-actions-ecr-role"
    Environment = var.environment
    Project     = var.project_name
  }
}

resource "aws_iam_role_policy" "github_actions_ecr" {
  count = local.enabled ? 1 : 0
  name  = "${var.project_name}-${var.environment}-github-actions-ecr-policy"
  role  = aws_iam_role.github_actions_ecr[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ECRAuthToken"
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Sid    = "ECRPushPullScoped"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage",
          "ecr:PutImage",
          "ecr:InitiateLayerUpload",
          "ecr:UploadLayerPart",
          "ecr:CompleteLayerUpload",
          "ecr:DescribeRepositories",
          "ecr:ListImages"
        ]
        Resource = var.ecr_repository_arns
      }
    ]
  })
}
