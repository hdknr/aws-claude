# アーキテクチャ

## コンポーネント

![コンポーネント構成](assets/images/architecture.png)

## 認証フロー (Claude 呼び出し)

1. 利用者が `aws sso login --profile <project>-<team>` を実行 (MFA、1 日 1 回)
2. IAM Identity Center が `ClaudeOperator-<team>` ロールの **短期 STS クレデンシャル**を発行
3. 利用者が `bin/claude-aws` を実行 → SSO 有効性を確認し、Claude Platform 用の env をセット:
   - `CLAUDE_CODE_USE_ANTHROPIC_AWS=1`
   - `ANTHROPIC_AWS_BASE_URL=https://aws-external-anthropic.<region>.api.aws`(通常は `AWS_REGION` から自動計算)
   - `ANTHROPIC_AWS_WORKSPACE_ID=<workspace-id>`
4. Claude Code が Claude Platform on AWS を呼ぶ。SDK は **IAM identity を OIDC token に変換**
   (`sts:GetWebIdentityToken`) し、`aws-external-anthropic:CreateInference` 権限で認可される
5. 呼び出しは CloudTrail に記録され、課金は workspace 経由で AWS 請求に集約される

## シークレットアクセスフロー

1. 利用者は同じ SSO セッションのまま `secret-get` / `secret-set` (skill / CLI) を使う
2. skill は `secretsmanager:GetSecretValue` で `/<project>/<team>/<name>` を**メモリ内に**取得
3. 生キーはファイルにも端末履歴にも Claude の context にも残さない (詳細は [30](30-secrets-manager.md))
4. Resource ARN が `/<project>/<team>/*` に限定されているため、profile を取り違えても
   他チームのシークレットは IAM が拒否する

## OpenTofu スタック構成

| モジュール | 作るもの |
| ---------- | -------- |
| `tofu/bootstrap/` | OpenTofu state を置く S3 bucket、(任意) GitHub Actions 用 OIDC deploy role |
| `tofu/` (メイン) | IAM Identity Center Permission Set (`ClaudeOperator-<team>`)、Secrets Manager のシークレット入れ物、利用者へ配る `~/.aws/config` / `.claude-aws.json` の雛形を output |

リージョンは 2 つ使う:

- **主リージョン** (`var.region`): Claude Platform on AWS / Secrets Manager
- **IdC home region** (`var.sso_region`): SSO Admin / Identity Store API はインスタンスの
  home region でしか叩けないため、`provider.aws.identity_center` alias で分離している

## なぜこの構成か

| 観点 | 評価 |
| ---- | ---- |
| 新規 SaaS アカウント | **不要** (既存 AWS アカウント内で完結) |
| API キー管理 | **不要** (Claude Platform on AWS の IAM 統合) |
| クレデンシャル配布 | SSO ログイン一本。短期 STS で自動失効 |
| チーム分離 | IAM Resource ARN で物理遮断 |
| 監査 | CloudTrail に SSO ログイン / ロール assume / Secrets 取得 / Claude 呼び出しが集約 |
| 課金 | AWS 請求に一本化 (workspace 単位で把握可能) |
| IaC | OpenTofu。値の差し替えだけで任意組織に展開可能 |
