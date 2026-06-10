# bootstrap モジュール

メインスタック (`../`) の OpenTofu state を置く S3 bucket を作る。任意で GitHub Actions 用の
OIDC deploy role も作る。state を置く場所を state で管理する循環を避けるため、独立モジュール
として最初に 1 回だけ apply する。

## 初回手順

```bash
cd tofu/bootstrap

# 1. local state で bucket を作る (backend.tf はまだ置かない)
cat > terraform.tfvars <<'EOF'
org_name               = "acme"
project_name           = "claude-aws"
region                 = "us-east-1"
tofu_state_bucket_name = "acme-claude-aws-tofu-state"   # グローバル一意に
# github_repo          = "acme/claude-aws-infra"        # CI を使う場合のみ
EOF

tofu init
tofu apply

# 2. 作った bucket を backend に設定して state を移行
cp backend.tf.example backend.tf
# backend.tf の bucket 名を tofu_state_bucket_name と一致させる
tofu init -migrate-state
```

## 出力

| output | 用途 |
| ------ | ---- |
| `tofu_state_bucket_name` | メインスタックの `../backend.tf` に設定する bucket 名 |
| `deploy_role_arn` | GitHub Actions の `role-to-assume` に設定 (CI を使う場合) |

## GitHub OIDC provider が既に存在する場合

AWS アカウントあたり OIDC provider は 1 個まで。既に
`token.actions.githubusercontent.com` の provider があるアカウントでは、`iam.tf` の
`aws_iam_openid_connect_provider.github` を `data` source に置き換えるか、`github_repo` を
空にして deploy role の作成自体をスキップする。
