# IAM Identity Center / Permission Set

利用者が `aws sso login` で引き受ける Permission Set の設計。実装は
`tofu/iam-identity-center.tf`。

## 前提 (AWS アカウント単位 / 初回のみ)

OpenTofu で管理**できない**設定が 2 つある。1 回だけ行う:

1. **IAM Identity Center インスタンスの有効化** — IaC で作成できない (AWS provider に
   `aws_ssoadmin_instance` リソースは無い)。次のいずれかで有効化する:
   - **組織インスタンス (推奨)**: AWS Organizations 管理アカウントの IdC Console で有効化
   - **アカウントインスタンス**: `aws sso-admin create-instance`(CLI、1 アカウント 1 個)
     ```bash
     aws sso-admin create-instance --name my-idc --region us-east-1
     ```
2. **MFA を必須化**: IdC Console > Settings > Authentication で
   「サインイン時に MFA デバイスを登録するよう要求する」を選択

どちらも IdC のグローバル/組織設定であり `aws_ssoadmin_*` リソースでは管理できない。
本キットは **インスタンスが有効化済み + MFA が有効**な前提で、`data.aws_ssoadmin_instances`
でインスタンスを参照する。

## Identity Store のユーザー/グループを tofu で作る (任意)

インスタンス本体は作れないが、その中身 (ユーザー/グループ/メンバーシップ) は OpenTofu で
管理できる。**ID ソースが「Identity Center ディレクトリ」のときのみ**有効 (Okta / AD 等の
外部 IdP 連携時は IdP 側で管理するため、これらの変数は空にする)。

```hcl
identity_store_groups = [
  { display_name = "platform-team", description = "Platform engineers" },
]
identity_store_users = [
  { user_name = "alice", display_name = "Alice", given_name = "Alice", family_name = "Doe", email = "alice@example.com" },
]
group_memberships = { "platform-team" = ["alice"] }

# 作ったグループを team の Permission Set に直接割り当てる
team_groups = { platform = ["platform-team"] }
```

`team_groups` を使うと、`operator_assignments` のように GUID を手で貼らずに、作成した
グループ名で割り当てができる (resource 参照で `group_id` が解決される)。作成したユーザーは
招待メールから初期パスワード設定 + MFA 登録を行う。実装は `tofu/identity-center-instance.tf`。

## Permission Set の構造

team ごとに `ClaudeOperator-<team>` (プレフィックスは `var.permission_set_prefix`) を作る。
各 Permission Set の inline policy は 4 つの Statement を持つ:

| Sid | 権限 | スコープ |
| --- | ---- | -------- |
| `InvokeClaudePlatform` | `aws-external-anthropic:CreateInference` / `CountTokens` / `GetModel` / `ListModels` / `GetWorkspace` | `workspace/<claude_workspace_id>` のみ |
| `GetWebIdentityTokenForClaudePlatform` | `sts:GetWebIdentityToken` / `sts:TagGetWebIdentityToken` | `sts::*:self` |
| `ReadOwnTeamSecrets` | `secretsmanager:GetSecretValue` / `DescribeSecret` | `/<project>/<team>/*` のみ |
| `UpdateOwnTeamSecrets` | `secretsmanager:PutSecretValue` / `TagResource` | `/<project>/<team>/*` のみ |

### 権限境界の意図

- ✅ **Claude 利用**: 指定 workspace への invoke のみ許可 (他 workspace は不可)
- ✅ **Read**: 自チームの全シークレットを `GetSecretValue` 可能 (呼び出し前に都度取得)
- ✅ **Update**: 自チームの既存シークレットを `PutSecretValue` で更新可 (セルフサービス)
- ❌ **Create**: `CreateSecret` は付与しない → 新規シークレットは管理者の `tofu apply` 経由
- ❌ **Delete**: `DeleteSecret` も付与しない (業務影響大)
- ❌ **他チーム**: Resource ARN を `/<project>/<team>/*` に限定 → 物理的に遮断

## Account Assignment (誰をどのチームに)

「どの IdC プリンシパル (USER / GROUP) を、どの team の Permission Set に割り当てるか」は
組織固有のため、`var.operator_assignments` に設定して初めて作られる:

```hcl
operator_assignments = {
  platform = [
    { principal_id = "9367e8a4-xxxx-...", principal_type = "GROUP" },
  ]
  data = [
    { principal_id = "11112222-xxxx-...", principal_type = "USER" },
  ]
}
```

- `principal_id` は **Identity Store の GUID** (ユーザー ID / グループ ID)。Console の
  Users / Groups 詳細、または `aws identitystore list-users --identity-store-id <id>` で確認
- 空 (`{}`) でも Permission Set 自体は作られる。割り当ては後から追加 apply で行える
- **GROUP 割り当てを推奨** — メンバーの増減を IdC のグループ管理だけで吸収でき、`tofu apply`
  が不要になる

## 複数チームを兼務する利用者

1 人が複数チームを担当する場合:

- 各 team の Permission Set にそのユーザー (またはユーザーが属するグループ) を割り当てる
- 利用者の `~/.aws/config` には team ごとの profile が並ぶが、**単一の `[sso-session]` を共有**
  するため `aws sso login` は 1 回で済む (詳細は [60 利用者ガイド](60-user-guide.md))
- profile を取り違えても、Resource ARN 限定により他チームのシークレットは IAM が拒否する

## セッション有効期間

`var.session_duration` (ISO8601、既定 `PT8H` = 8 時間)。期限切れ後は `aws sso login` で
取り直す。Permission Set の権限を変更したときも、既存セッションには反映されないため
`aws sso logout && aws sso login` で短期 STS を取り直す必要がある。

## 確認コマンド

```bash
cd tofu

# Permission Set 名 (= ~/.aws/config の sso_role_name)
tofu output team_permission_set_names

# Permission Set ARN
tofu output team_permission_set_arns
```

## 監査

- **CloudTrail**: SSO ログイン / ロール assume / Secrets `GetSecretValue` / Claude 呼び出し
- **IdC のアクセスログ**: 誰がいつどの Permission Set でログインしたか

不審なアクセスが疑われる場合は IdC で当該ユーザーを即時無効化できる。
