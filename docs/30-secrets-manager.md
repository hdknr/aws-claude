# Secrets Manager とシークレット配布

外部 SaaS のトークン等を集中管理し、チーム単位に分離して配布する設計。実装は
`tofu/secretsmanager.tf` と `bin/secret-get.mjs` / `bin/secret-set.mjs`。

> Claude 利用だけが目的でシークレット配布が不要なら、このページは飛ばしてよい
> (`secrets_per_team = []` のままにする)。

## 命名規約

```
/<project>/<team>/<name>    team スコープ (利用者がセルフサービス更新)
/<project>/_shared/<name>   組織横断・管理者専用 (team からは見えない)
```

**1 つのシークレット = 1 つの JSON オブジェクト**。同じ管理画面・同じローテーション
サイクルで発行する値はまとめて 1 シークレットにするのが AWS の推奨。

例 (`secrets_per_team = ["github", "internal-api"]`、`teams = ["platform"]`):

```
/claude-aws/platform/github       { token, ... }
/claude-aws/platform/internal-api { base_url, api_key }
/claude-aws/_shared/org-wide-key  { api_key }   # shared_secrets で作成
```

## 入れ物だけ作り、値は手動投入

OpenTofu は **シークレットの入れ物 (空の placeholder)** だけを作る。実値は OpenTofu state に
入れたくないため、`lifecycle.ignore_changes = [secret_string]` で投入後の値を上書きしない。

```hcl
# tofu/secretsmanager.tf (抜粋)
resource "aws_secretsmanager_secret_version" "team" {
  secret_id     = each.value.id
  secret_string = jsonencode({ _placeholder = "..." })
  lifecycle { ignore_changes = [secret_string] }
}
```

placeholder 値は `_placeholder` で始まる。アプリ側はこれを検出して該当処理を no-op にできる。

## 値の投入: 二段構成

| フェーズ | 主体 | 操作 |
| -------- | ---- | ---- |
| **入れ物の作成 (bootstrap)** | 管理者 | `tofu apply` で placeholder シークレットを作る (`CreateSecret`) |
| **値の投入・更新** | 利用者 (セルフサービス) | `bin/secret-set.mjs` で `PutSecretValue` |
| **削除** | 管理者のみ | `tofu` でリソース削除 (`DeleteSecret` は利用者に付与しない) |

新規シークレットの追加 = `var.secrets_per_team` に名前を足して `tofu apply`。これにより
**IAM ポリシー (Resource ARN) と入れ物を必ず同時に整備**でき、権限の付け忘れが起きない。

## 安全な投入 (`bin/secret-set.mjs`)

利用者が生キーを安全に投入するための CLI。セキュリティ不変条件:

1. **値は echo-off (伏字) で stdin から直接受け取る** — Claude の context にも argv にも渡さない
2. **`PutSecretValue` へは一時ファイル (mode 0600) 経由 `file://`** で渡す — プロセス一覧・
   シェル履歴への露出を避け、直後に削除する
3. **既存シークレットの値更新のみ** — 新規作成 (`CreateSecret`) はしない
4. **監査タグを自動付与** — `last_updated_by` (CallerIdentity ARN) / `last_updated_at` (ISO8601)

```bash
# 例: platform チームの github シークレットに token を投入
node bin/secret-set.mjs --team platform --name github --keys token
#   token: ****************   ← 伏字入力
# UPDATED
```

## 安全な点検 (`bin/secret-get.mjs`)

投入結果を**マスク表示**で確認する。生キーは画面・ログ・Claude の context に一切出さない:

```bash
node bin/secret-get.mjs --team platform --name github
# secret: /claude-aws/platform/github
# --- fields (masked) ---
#   token: ghp_****
# --- audit tags ---
#   last_updated_by: arn:aws:sts::...:assumed-role/.../alice
#   last_updated_at: 2026-01-15T03:21:00.000Z
```

`--project` / `--team` は `.claude-aws.json` の `project` / `team` からも解決される
(引数省略可)。

## 取り扱い原則

1. **生キーをローカルに保存しない** — skill / CLI は取得後メモリ内のみで使用
2. **生キーをログに出さない** — マスク表示を徹底
3. **権限最小化** — 利用者は自チーム分のみ参照可 (IAM の Resource ARN 限定)
4. **アクセス監査** — シークレット参照は CloudTrail に自動記録
5. **誤コミット防止** — リポジトリで secret scanning + push protection を有効化、
   `.gitignore` で `*.secrets.json` 等を除外

## ローテーション

- 外部 SaaS 側でキーを再発行 → `bin/secret-set.mjs` で投入 (タグ `last_updated_at` が更新される)
- 推奨サイクル (例: 90 日) は組織で定める
- CloudWatch / 定期 Lambda で `last_updated_at` の経過日数を監視し、古いものを通知する運用が
  組める (本キットには監視 Lambda は含まないが、タグ設計はそれを前提にしている)
