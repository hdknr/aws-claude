# =============================================================================
# IAM Identity Center インスタンスの参照 + Identity Store (ユーザー/グループ) 管理
#
# ■ インスタンス本体は IaC で「作成」できない
#   IAM Identity Center インスタンスの有効化は AWS の API/IaC で作成できない
#   (AWS provider に aws_ssoadmin_instance リソースは無い)。インスタンスは次のいずれかで
#   1 回だけ有効化しておく:
#     - 組織インスタンス (推奨): Organizations 管理アカウントの Console で有効化
#     - アカウントインスタンス: `aws sso-admin create-instance` (CLI、1 アカウント 1 個)
#   詳細は docs/20-iam-identity-center.md を参照。本スタックは有効化済みインスタンスを参照する。
#
# ■ Identity Store の中身 (ユーザー/グループ/メンバーシップ) は IaC で管理できる
#   ID ソースが「Identity Center ディレクトリ」のときのみ作成可能
#   (Okta / AD 等の外部 IdP 連携時は IdP 側で管理するため空のままにする)。
# =============================================================================

data "aws_ssoadmin_instances" "main" {
  provider = aws.identity_center
}

locals {
  # 後続の Permission Set / Account Assignment / Identity Store が使う共通値。
  sso_instance_arn  = one(data.aws_ssoadmin_instances.main.arns)
  identity_store_id = one(data.aws_ssoadmin_instances.main.identity_store_ids)
}

# --- Identity Store グループ ---
resource "aws_identitystore_group" "this" {
  for_each = { for g in var.identity_store_groups : g.display_name => g }
  provider = aws.identity_center

  identity_store_id = local.identity_store_id
  display_name      = each.value.display_name
  description       = each.value.description
}

# --- Identity Store ユーザー ---
resource "aws_identitystore_user" "this" {
  for_each = { for u in var.identity_store_users : u.user_name => u }
  provider = aws.identity_center

  identity_store_id = local.identity_store_id
  user_name         = each.value.user_name
  display_name      = each.value.display_name

  name {
    given_name  = each.value.given_name
    family_name = each.value.family_name
  }

  emails {
    value   = each.value.email
    primary = true
  }
}

# --- グループメンバーシップ (group_name -> [user_name, ...]) ---
locals {
  membership_pairs = merge([
    for group, users in var.group_memberships : {
      for u in users : "${group}:${u}" => { group = group, user = u }
    }
  ]...)
}

resource "aws_identitystore_group_membership" "this" {
  for_each = local.membership_pairs
  provider = aws.identity_center

  identity_store_id = local.identity_store_id
  group_id          = aws_identitystore_group.this[each.value.group].group_id
  member_id         = aws_identitystore_user.this[each.value.user].user_id
}

# --- このスタックで作ったグループを team の Permission Set に割り当てる ---
# var.team_groups (team -> [group_name, ...]) を flat 化して Account Assignment を作る。
# 既存プリンシパルの GUID を手で貼る var.operator_assignments とは独立 (併用可)。
locals {
  team_group_pairs = merge([
    for team, groups in var.team_groups : {
      for g in groups : "${team}:GROUP:${g}" => { team = team, group = g }
    }
  ]...)
}

resource "aws_ssoadmin_account_assignment" "team_group" {
  for_each = local.team_group_pairs
  provider = aws.identity_center

  instance_arn       = local.sso_instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.team[each.value.team].arn

  principal_id   = aws_identitystore_group.this[each.value.group].group_id
  principal_type = "GROUP"

  target_id   = data.aws_caller_identity.current.account_id
  target_type = "AWS_ACCOUNT"
}
