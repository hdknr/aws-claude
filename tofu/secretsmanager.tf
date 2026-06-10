# =============================================================================
# Secrets Manager — シークレットの入れ物だけを作る (実値は手動投入)。
#
# 命名規約: /<project_name>/<team>/<name>   (team スコープ、利用者がセルフサービス更新)
#           /<project_name>/_shared/<name>  (組織横断、管理者専用)
#
# 値は placeholder で初期化し、lifecycle.ignore_changes で OpenTofu が上書きしない
# ようにする。実値は bin/secret-set.mjs / aws CLI で投入する。
# =============================================================================

# --- team スコープのシークレット (var.teams × var.secrets_per_team) ---
resource "aws_secretsmanager_secret" "team" {
  for_each = local.team_secret_pairs

  name        = "${local.secrets_prefix}/${each.value.team}/${each.value.name}"
  description = "Credentials '${each.value.name}' for team '${each.value.team}' (JSON)"

  tags = {
    Team   = each.value.team
    Secret = each.value.name
  }
}

resource "aws_secretsmanager_secret_version" "team" {
  for_each = aws_secretsmanager_secret.team

  secret_id = each.value.id
  secret_string = jsonencode({
    _placeholder = "Set actual values via: bin/secret-set.mjs or aws secretsmanager put-secret-value --secret-id ${each.value.name} --secret-string '{...}'"
  })

  lifecycle {
    ignore_changes = [secret_string] # 手動投入後の値を OpenTofu が上書きしない
  }
}

# --- 組織横断 / 管理者専用のシークレット (var.shared_secrets) ---
resource "aws_secretsmanager_secret" "shared" {
  for_each = toset(var.shared_secrets)

  name        = "${local.secrets_prefix}/_shared/${each.value}"
  description = "Shared admin-managed credential '${each.value}' (JSON)"

  tags = {
    Team   = "_shared"
    Secret = each.value
  }
}

resource "aws_secretsmanager_secret_version" "shared" {
  for_each = aws_secretsmanager_secret.shared

  secret_id = each.value.id
  secret_string = jsonencode({
    _placeholder = "Set actual values via aws secretsmanager put-secret-value (admin only)"
  })

  lifecycle {
    ignore_changes = [secret_string]
  }
}
