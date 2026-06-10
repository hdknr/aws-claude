output "team_permission_set_arns" {
  description = "team -> Permission Set ARN。割り当て確認や手動 assignment 用。"
  value       = { for t, ps in aws_ssoadmin_permission_set.team : t => ps.arn }
}

output "team_permission_set_names" {
  description = "team -> Permission Set 名 (= ~/.aws/config の sso_role_name に使う)。"
  value       = { for t, ps in aws_ssoadmin_permission_set.team : t => ps.name }
}

output "team_secret_arns" {
  description = "team/<name> -> シークレット ARN。"
  value       = { for k, s in aws_secretsmanager_secret.team : k => s.arn }
}

output "shared_secret_arns" {
  description = "管理者専用シークレット名 -> ARN。"
  value       = { for k, s in aws_secretsmanager_secret.shared : k => s.arn }
}

output "identity_center_instance_arn" {
  description = "使用中の IAM Identity Center インスタンス ARN (作成 or 既存)。"
  value       = local.sso_instance_arn
}

output "identity_store_id" {
  description = "使用中の Identity Store ID。"
  value       = local.identity_store_id
}

output "identity_store_group_ids" {
  description = "作成した Identity Store グループ: display_name -> group_id。"
  value       = { for name, g in aws_identitystore_group.this : name => g.group_id }
}

output "identity_store_user_ids" {
  description = "作成した Identity Store ユーザー: user_name -> user_id。"
  value       = { for name, u in aws_identitystore_user.this : name => u.user_id }
}

output "account_id" {
  description = "このスタックをデプロイした AWS アカウント ID。"
  value       = data.aws_caller_identity.current.account_id
}

# 利用者へ配る ~/.aws/config の雛形 (team ごと)。
# sso_start_url が未設定なら該当行が空欄になる (後で手で埋める)。
output "aws_config_snippets" {
  description = <<-EOT
    team -> ~/.aws/config に貼り付ける ini snippet。
    `tofu output -raw aws_config_snippets` では map なので、
    `tofu output -json aws_config_snippets | jq -r '.<team>'` で 1 件取り出す。
  EOT
  value = {
    for t, ps in aws_ssoadmin_permission_set.team : t => <<-INI
      [profile ${var.project_name}-${t}]
      sso_session = ${var.project_name}
      sso_account_id = ${data.aws_caller_identity.current.account_id}
      sso_role_name = ${ps.name}
      region = ${var.region}
      output = json

      [sso-session ${var.project_name}]
      sso_start_url = ${var.sso_start_url}
      sso_region = ${var.sso_region}
      sso_registration_scopes = sso:account:access
    INI
  }
}

# launcher / クライアント設定の雛形 (.claude-aws.json に書く値)。
output "claude_aws_client_config" {
  description = "team -> bin/claude-aws launcher 用 .claude-aws.json の中身。"
  value = {
    for t, ps in aws_ssoadmin_permission_set.team : t => jsonencode({
      profile     = "${var.project_name}-${t}"
      region      = var.region
      workspaceId = var.claude_workspace_id
    })
  }
}
