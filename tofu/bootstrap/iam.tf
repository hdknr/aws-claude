# GitHub OIDC + deploy role (任意)。
#
# GitHub Actions から OpenTofu を回したい場合のみ (var.github_repo を設定したとき) 作る。
# ローカルの aws sso login だけで運用するなら github_repo は空のままで良い。
#
# 注意: GitHub OIDC provider は AWS アカウントあたり 1 個しか作れない。既に存在する
# アカウントでは data source への差し替えが必要 (README 参照)。

resource "aws_iam_openid_connect_provider" "github" {
  count = var.github_repo == "" ? 0 : 1

  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]

  # GitHub Actions OIDC thumbprint (互換のため指定。2023-07 以降 AWS は自動検証)。
  thumbprint_list = [
    "6938fd4d98bab03faadb97b34396831e3780aea1",
    "1c58a3a8518e8759bf075b76b750d4f2df264fcd",
  ]
}

resource "aws_iam_role" "deploy" {
  count = var.github_repo == "" ? 0 : 1

  name        = "${var.project_name}-deploy-role"
  description = "Assumed by GitHub Actions (${var.github_repo}) for OpenTofu deploys"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github[0].arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          }
          StringLike = {
            "token.actions.githubusercontent.com:sub" = "repo:${var.github_repo}:*"
          }
        }
      },
    ]
  })
}

# 初期は AdministratorAccess を付与 (Permission Set / Secrets Manager 全般を管理する想定)。
# 本番では必要範囲に絞り込むことを推奨。
resource "aws_iam_role_policy_attachment" "deploy_admin" {
  count = var.github_repo == "" ? 0 : 1

  role       = aws_iam_role.deploy[0].name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}
