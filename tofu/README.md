# tofu — メインスタック

任意の組織が **AWS + Claude の利用をオンボーディング**するための OpenTofu スタック。
作るものは大きく 2 つ:

1. **IAM Identity Center の Permission Set** (`iam-identity-center.tf`)
   — 利用者が `aws sso login` で引き受けるロール。Claude Platform on AWS の invoke と、
   自チームのシークレット get/put を許可する。
2. **Secrets Manager のシークレット入れ物** (`secretsmanager.tf`)
   — team 単位 / 組織共通のクレデンシャルを置く場所 (実値は後から投入)。

## 前提

- AWS アカウントで **IAM Identity Center が有効** (組織インスタンス or アカウントインスタンス)
- IdC で **MFA 必須**設定済み (Console / 組織ポリシー)
- Anthropic Console で **Claude Platform on AWS の workspace** を発行済み (`wrkspc_...`)
- `bootstrap/` を apply 済み (state backend bucket がある)
- `tofu` (OpenTofu 1.9+) / `aws` CLI v2

## 手順

```bash
cd tofu

cp backend.tf.example backend.tf          # bucket 名を bootstrap の出力に合わせる
cp terraform.tfvars.example terraform.tfvars
$EDITOR terraform.tfvars                   # org_name / claude_workspace_id / teams を設定

tofu init
tofu plan
tofu apply
```

## apply 後

```bash
# 利用者へ配る ~/.aws/config 雛形 (team=default の例)
tofu output -json aws_config_snippets | jq -r '.default'

# Permission Set 名 (= sso_role_name)
tofu output team_permission_set_names

# launcher 用 .claude-aws.json の中身
tofu output -json claude_aws_client_config | jq -r '.default'
```

利用者側のセットアップは [docs/60-user-guide.md](../docs/60-user-guide.md) を参照。

## 主要変数

| 変数 | 必須 | 既定 | 説明 |
| ---- | :--: | ---- | ---- |
| `org_name` | ✅ | — | タグ用の組織 slug |
| `claude_workspace_id` | ✅ | — | Claude Platform on AWS workspace ID |
| `project_name` | | `claude-aws` | リソース名 / Secrets prefix の元 |
| `region` | | `us-east-1` | Claude Platform / Secrets Manager のリージョン |
| `sso_region` | | `us-east-1` | IdC home region |
| `teams` | | `["default"]` | シークレット/権限のスコープ単位 |
| `secrets_per_team` | | `[]` | 各 team に作るシークレット名 |
| `shared_secrets` | | `[]` | 組織横断・管理者専用シークレット |
| `operator_assignments` | | `{}` | team -> IdC プリンシパル割り当て |
| `sso_start_url` | | `""` | IdC アクセスポータル URL (snippet 生成用) |

全変数は `variables.tf` を参照。

## 設計上の不変条件

- **テナント/チーム分離は IAM の Resource ARN で物理的に担保**: Permission Set の
  Secrets 権限は `/<project>/<team>/*` に限定。profile を取り違えても他チームの
  シークレットは IAM が拒否する。
- **CreateSecret / DeleteSecret は付与しない**: 新規シークレットの作成と削除は管理者の
  `tofu apply` 経由のみ。利用者は既存値の更新 (`PutSecretValue`) までしかできない。
- **Claude API キー不要**: Claude Platform on AWS の IAM 統合で、デスクトップの Claude Code が
  `aws-external-anthropic:CreateInference` 権限ベースに認可される。
