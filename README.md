# AWS + Claude オンボーディングキット

任意の組織が **Claude Platform on AWS** を導入し、**AWS IAM Identity Center (SSO) 経由で
クレデンシャルを配布**する仕組みを、OpenTofu で再現可能にしたツールキット。特定企業・特定
ドメインに依存しない汎用構成で、自組織の値を差し替えるだけで使える。

- **API キー不要** — Claude を AWS IAM 認証で呼ぶ (Claude Platform on AWS)。課金は AWS に集約、
  呼び出しは CloudTrail に記録
- **配布は SSO ログイン一本** — 利用者は `aws sso login` を 1 日 1 回するだけ (MFA・短期 STS)
- **チーム分離は IAM で物理担保** — シークレットは `/<project>/<team>/*` に限定
- **デスクトップ launcher** — `bin/claude-aws` で Claude Code を AWS 経路で起動 (opt-in)

## クイックスタート

### 管理者

```bash
# 1. state backend を作る
cd tofu/bootstrap
# terraform.tfvars を作成 (README 参照) → tofu init && tofu apply
# backend.tf を設定 → tofu init -migrate-state

# 2. メインスタックを apply
cd ..
cp backend.tf.example backend.tf            # bucket 名を合わせる
cp terraform.tfvars.example terraform.tfvars
$EDITOR terraform.tfvars                      # org_name / claude_workspace_id / teams
tofu init && tofu apply

# 3. 利用者へ配る情報を生成
tofu output -json aws_config_snippets    | jq -r '.<team>'
tofu output -json claude_aws_client_config | jq -r '.<team>'
```

詳細: [docs/50-admin-onboarding.md](docs/50-admin-onboarding.md)

### 利用者

```bash
# 1. ~/.aws/config を整備 (管理者から受け取った snippet)
node bin/aws-config-setup.mjs --snippet-file snippet.txt

# 2. ログイン (1日1回)
aws sso login --profile <project>-<team>
node bin/sso-check.mjs

# 3. Claude を AWS 経由で起動 (.claude-aws.json を置いてから)
./bin/claude-aws
```

詳細: [docs/60-user-guide.md](docs/60-user-guide.md)

## 構成

```
.
├── tofu/                 # OpenTofu スタック
│   ├── *.tf              # Permission Set / Secrets Manager / outputs
│   ├── bootstrap/        # state backend bucket + (任意) GitHub OIDC
│   ├── backend.tf.example
│   └── terraform.tfvars.example
├── bin/                  # 配布する CLI / launcher (Node 標準のみ、依存ゼロ)
│   ├── claude-aws        # Claude Platform on AWS launcher
│   ├── aws-config-setup.mjs
│   ├── sso-check.mjs
│   ├── secret-get.mjs
│   └── secret-set.mjs
├── .claude-aws.json.example
└── docs/                 # ドキュメント (index.md から)
```

## 前提

- AWS アカウントで IAM Identity Center が有効 + MFA 必須化済み
- Anthropic Console で Claude Platform on AWS の workspace 発行済み (`wrkspc_...`)
- ローカルに AWS CLI v2 / OpenTofu 1.9+ / Node 20+ / Claude Code CLI

## ドキュメント

[docs/index.md](docs/index.md) から。概要・アーキテクチャ・IAM・Secrets・launcher・
管理者/利用者手順・開発環境を収録。

### ドキュメントサイト (mkdocs + uv)

Python 依存は **uv** で管理する (`pyproject.toml` / `uv.lock`)。mkdocs-material で
`docs/` を静的サイトとして表示できる:

```bash
uv sync                      # 依存をインストール (.venv を作成)
uv run mkdocs serve          # http://127.0.0.1:8000 でプレビュー
uv run mkdocs build --strict # 静的サイトを site/ に生成 (リンク切れを厳格チェック)
```

`uv` 未導入なら https://docs.astral.sh/uv/ を参照。
