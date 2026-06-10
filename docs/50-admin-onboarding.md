# 管理者向けオンボーディング手順

組織で AWS + Claude の利用を立ち上げる管理者が、ゼロから一通り設定する手順。

## 0. 事前準備 (1 回のみ)

| 項目 | 内容 |
| ---- | ---- |
| AWS アカウント | 利用するアカウントを決める |
| IAM Identity Center | インスタンスを有効化 (IaC 不可)。組織インスタンスは Console、アカウントインスタンスは `aws sso-admin create-instance`。詳細 [20](20-iam-identity-center.md#前提-aws-アカウント単位--初回のみ) |
| MFA 必須化 | IdC Console > Settings > Authentication で MFA 登録を必須に ([20](20-iam-identity-center.md#前提-aws-アカウント単位--初回のみ)) |
| Claude Platform on AWS | AWS Console でサインアップ → 組織作成 → workspace ID (`wrkspc_...`) を控える。手順は [15](15-claude-platform-setup.md#フェーズ-1-アカウントの有効化-管理者) |
| ツール | `aws` CLI v2 / `tofu` (OpenTofu 1.9+) / Node 20+ をローカルに用意 |

## 1. state backend を作る (bootstrap)

```bash
cd tofu/bootstrap
cat > terraform.tfvars <<'EOF'
org_name               = "acme"
project_name           = "claude-aws"
region                 = "us-east-1"
tofu_state_bucket_name = "acme-claude-aws-tofu-state"   # グローバル一意に
EOF

tofu init
tofu apply

cp backend.tf.example backend.tf      # bucket 名を tofu_state_bucket_name に合わせる
tofu init -migrate-state
```

詳細はリポジトリの `tofu/bootstrap/README.md`。

## 2. メインスタックを apply する

```bash
cd ../            # tofu/
cp backend.tf.example backend.tf      # bucket 名を bootstrap の出力に合わせる
cp terraform.tfvars.example terraform.tfvars
$EDITOR terraform.tfvars
```

最低限の設定:

```hcl
org_name            = "acme"
claude_workspace_id = "wrkspc_xxxxxxxxxxxxxxxxxxxxxxxx"
region              = "us-east-1"
sso_region          = "us-east-1"
sso_start_url       = "https://acme.awsapps.com/start"
teams               = ["platform", "data"]      # 組織の分離単位
secrets_per_team    = ["github"]                # 不要なら []
```

```bash
tofu init
tofu plan
tofu apply
```

これで `ClaudeOperator-platform` / `ClaudeOperator-data` の Permission Set と、各チームの
placeholder シークレットが作られる。

## 3. 利用者を Permission Set に割り当てる

IdC でユーザー / グループを用意し、`var.operator_assignments` に GUID を設定して再 apply:

```hcl
operator_assignments = {
  platform = [
    { principal_id = "<group-guid>", principal_type = "GROUP" },
  ]
}
```

```bash
tofu apply
```

> **グループ割り当てを推奨**。メンバーの増減を IdC のグループ管理だけで吸収でき、`tofu apply`
> が不要になる。GUID は IdC Console の Users / Groups か
> `aws identitystore list-groups --identity-store-id <id>` で確認。
>
> **グループ/ユーザー自体も tofu で作る場合**は `identity_store_groups` / `identity_store_users`
> / `group_memberships` / `team_groups` を使う (ID ソースが Identity Center ディレクトリのとき)。
> `team_groups` なら GUID を貼らずグループ名で割り当てられる。詳細 [20](20-iam-identity-center.md#identity-store-のユーザーグループを-tofu-で作る-任意)。

## 4. 利用者へ配る情報を生成する

```bash
# ~/.aws/config 雛形 (team ごと)
tofu output -json aws_config_snippets | jq -r '.platform'

# launcher 用 .claude-aws.json
tofu output -json claude_aws_client_config | jq -r '.platform'
```

この 2 つを利用者に渡す。利用者側の手順は [60 利用者ガイド](60-user-guide.md) を参照。

## 5. 利用者を招待する (初回サインインの開通)

> **このキットに「招待メールを送る」自動化は含まれない (意図的)**。IdC のアクティベーション
> メール送信や OTP 発行は **Console/専用 API 操作**で、宣言的な Terraform リソースが存在しない
> ため。SES 依存を避け汎用性を保つ目的でも、招待は AWS 標準の経路で行う設計にしている。

ユーザーの作成元 (ID ソース) によって経路が分かれる:

- **ID ソースが「Identity Center ディレクトリ」(`identity_store_users` 等で作成 or Console 作成)**:
  ユーザー作成時に IdC が**アクティベーションメール**(初期パスワード設定リンク)を送る。
  事前に IdC Console > Settings > Authentication の Standard authentication で
  **Send email OTP** を有効化しておくこと。
  メールが届かない場合のフォールバック: IdC Console > Users > 対象ユーザー >
  **Reset password → Generate a one-time password** で OTP を発行し、別経路で本人へ渡す
  (この操作も Console 専用)。
- **外部 IdP (Okta / AD 等) 連携**: ユーザー招待・パスワード・MFA は **IdP 側**で管理する。

いずれの場合も、利用者は届いた経路で **初期パスワード設定 + MFA デバイス登録**を行う。
あわせて手順 4 で生成した **`~/.aws/config` snippet と `.claude-aws.json`** を、組織の任意の
安全な経路 (社内チャット / 1Password 等) で本人へ渡す (これらに生クレデンシャルは含まれない)。

> 招待メール文面に snippet を同梱して自動送信したい場合は、SES ベースの送信ツールを別途
> 用意する必要がある (本キットの範囲外)。

## 6. シークレットの初期投入 (必要なら)

- **利用者自身が発行できる**トークン (個人の SaaS キー等) → 利用者に
  `bin/secret-set.mjs` で投入してもらう
- **管理者しか発行できない**組織共通の値 → `shared_secrets` に追加し、管理者が
  `aws secretsmanager put-secret-value` で投入する

## 管理者にしかできない操作

| 操作 | 理由 |
| ---- | ---- |
| 新規シークレットの作成 (`CreateSecret`) | IAM ポリシーと同時整備が必要 → `tofu apply` 経由 |
| Permission Set / IAM の変更 | OpenTofu 経由。利用者に実行権限はない |
| シークレットの完全削除 (`DeleteSecret`) | 業務影響大。利用者には付与しない |
| 不審アクセス検知時の即時無効化 | IdC でユーザーを無効化 |
| `_shared/*` シークレットの投入 | 組織横断のため管理者管理 |

## 運用時のチェックリスト

- [ ] 新しいチームを足す → `teams` に追加して `tofu apply`
- [ ] 新しいシークレット種別を足す → `secrets_per_team` に追加して `tofu apply`
- [ ] メンバー追加 → IdC のグループにユーザーを追加 (グループ割り当てなら apply 不要)
- [ ] 退職者 → IdC でユーザー無効化 / グループから除外
- [ ] Permission Set を変更した → 利用者に `aws sso logout && aws sso login` を案内
