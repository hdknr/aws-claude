# =============================================================================
# IAM Identity Center: team 単位の Permission Set
#
# クレデンシャル配布基盤の中核。team 単位の Permission Set を作り、利用者は
#   aws sso login → <prefix><team> ロールを引き受けて、
#     1. Claude Platform on AWS を IAM 認証で呼ぶ (API キー不要)
#     2. 自 team のシークレットのみ get / put する (他 team は ARN で物理遮断)
# だけを行える。
#
# 注意:
# - SSO Admin / Identity Store API は IdC インスタンスの home region で叩くため、
#   全リソースで provider = aws.identity_center を指定する (var.sso_region)。
# - MFA 必須化は IdC のグローバル設定 (Console / 組織ポリシー) で行うもので、
#   aws_ssoadmin_* リソースでは管理できない。本スタックは MFA が有効である前提。
# - Account Assignment は var.operator_assignments を設定したときのみ作られる
#   (誰がどの team 担当かは組織固有のため)。
# =============================================================================

# インスタンス ARN / Identity Store ID の解決は identity-center-instance.tf で行う
# (local.sso_instance_arn / local.identity_store_id)。既存インスタンスを使うか、
# このスタックで作るかは var.create_identity_center_instance で切り替わる。

resource "aws_ssoadmin_permission_set" "team" {
  for_each = toset(var.teams)
  provider = aws.identity_center

  name = "${var.permission_set_prefix}${each.value}"
  # Permission Set の description は ASCII / Latin-1 のみ (CJK 不可) のため英語。
  description      = "Claude on AWS + own-team secrets for team '${each.value}'"
  instance_arn     = local.sso_instance_arn
  session_duration = var.session_duration
}

# team ごとの inline policy:
#   - Claude Platform on AWS の invoke (workspace ARN 限定)
#   - 自 team シークレットの read / update (CreateSecret / DeleteSecret は付与しない)
data "aws_iam_policy_document" "team" {
  for_each = toset(var.teams)

  # --- Claude Platform on AWS (IAM 認証経路) ---
  # `bin/claude-aws` launcher 経由でデスクトップから Claude Code が直接叩く。
  statement {
    sid    = "InvokeClaudePlatform"
    effect = "Allow"
    actions = [
      "aws-external-anthropic:CreateInference",
      "aws-external-anthropic:CountTokens",
      "aws-external-anthropic:GetModel",
      "aws-external-anthropic:ListModels",
      "aws-external-anthropic:GetWorkspace",
    ]
    resources = [
      "arn:aws:aws-external-anthropic:${var.region}:*:workspace/${var.claude_workspace_id}",
    ]
  }

  # Claude Platform SDK は IAM identity を OIDC token に変換して Anthropic API に渡す
  # (Outbound Web Identity Federation)。GetWebIdentityToken = token 取得、
  # TagGetWebIdentityToken = token に session tag を付与。
  statement {
    sid    = "GetWebIdentityTokenForClaudePlatform"
    effect = "Allow"
    actions = [
      "sts:GetWebIdentityToken",
      "sts:TagGetWebIdentityToken",
    ]
    resources = ["arn:aws:sts::*:self"]
  }

  # --- 自 team シークレットの read ---
  # 利用者は生キーを直接扱わず、skill / ツールが外部 API 呼び出し前に都度取得する。
  statement {
    sid       = "ReadOwnTeamSecrets"
    effect    = "Allow"
    actions   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
    resources = ["arn:aws:secretsmanager:${var.region}:${data.aws_caller_identity.current.account_id}:secret:${local.secrets_prefix}/${each.value}/*"]
  }

  # --- 自 team シークレットの値更新 (既存のみ) ---
  # PutSecretValue は既存 secret の値更新のみ (新規作成 = CreateSecret は非許可)。
  # セルフサービスでの credential 投入用。TagResource は監査タグ付与用。
  statement {
    sid       = "UpdateOwnTeamSecrets"
    effect    = "Allow"
    actions   = ["secretsmanager:PutSecretValue", "secretsmanager:TagResource"]
    resources = ["arn:aws:secretsmanager:${var.region}:${data.aws_caller_identity.current.account_id}:secret:${local.secrets_prefix}/${each.value}/*"]
  }
}

resource "aws_ssoadmin_permission_set_inline_policy" "team" {
  for_each = toset(var.teams)
  provider = aws.identity_center

  instance_arn       = local.sso_instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.team[each.value].arn
  inline_policy      = data.aws_iam_policy_document.team[each.value].json
}

# Account Assignment: 利用者 principal を当該アカウント内の Permission Set に割り当てる。
# var.operator_assignments を設定したときだけ作られる。
resource "aws_ssoadmin_account_assignment" "team" {
  for_each = local.operator_assignment_pairs
  provider = aws.identity_center

  instance_arn       = local.sso_instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.team[each.value.team].arn

  principal_id   = each.value.principal_id
  principal_type = each.value.principal_type

  target_id   = data.aws_caller_identity.current.account_id
  target_type = "AWS_ACCOUNT"
}
