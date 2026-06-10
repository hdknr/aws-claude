# Claude Platform on AWS launcher

`bin/claude-aws` は、Claude Code を **Claude Platform on AWS (AWS IAM 認証経路)** で起動する
ラッパー。

## 2 つの起動経路

| 起動方法 | 認証経路 | 用途 |
| -------- | -------- | ---- |
| `claude` (直接) | `/login` (Anthropic Console アカウント) | 個人の Claude Code アカウントでの通常作業 |
| `./bin/claude-aws` | **Claude Platform on AWS** (AWS IAM) | API キー不要・AWS 集約課金・CloudTrail 監査を伴う組織利用 |

両経路とも CLI 機能・skill 動作は同一で、**認証と請求経路だけ**が異なる。組織として
監査・予算を一本化したいときは launcher 経路を使う。生の `claude` を阻害しない opt-in 設計。

## 動作

`bin/claude-aws` を実行すると:

1. 設定 (profile / region / workspaceId) を解決する (下記「設定の解決順」)
2. `aws sts get-caller-identity --profile <profile>` で SSO セッションの有効性を確認
3. 期限切れなら `aws sso login --profile <profile>` を対話起動
4. 次の env をセットして `claude` を起動 (引数はそのまま透過):
   - `CLAUDE_CODE_USE_ANTHROPIC_AWS=1`
   - `ANTHROPIC_AWS_BASE_URL=https://aws-external-anthropic.<region>.api.aws`(base URL は
     `AWS_REGION` から自動計算されるため通常は省略可。launcher は明示する)
   - `ANTHROPIC_AWS_WORKSPACE_ID=<workspace-id>`
   - `AWS_PROFILE` / `AWS_REGION`

## 設定の解決順 (先勝ち)

1. **環境変数**: `CLAUDE_AWS_PROFILE` / `CLAUDE_AWS_REGION` / `CLAUDE_AWS_WORKSPACE_ID`
2. **`.claude-aws.json`** — カレントから上方向に探索:
   ```json
   {
     "profile": "claude-aws-platform",
     "region": "us-east-1",
     "workspaceId": "wrkspc_xxxxxxxxxxxxxxxxxxxxxxxx",
     "team": "platform"
   }
   ```
3. `region` は `AWS_REGION` → 既定 `us-east-1`

`profile` と `workspaceId` のどちらも解決できない場合はエラーで止まる。`team` は
`secret-get` / `secret-set` がシークレット ID を組み立てる際に使う (launcher 自体は使わない)。

`.claude-aws.json` の中身は OpenTofu の output から取れる:

```bash
cd tofu
tofu output -json claude_aws_client_config | jq -r '.platform'
```

## 配布方法

プロジェクトのリポジトリに `bin/claude-aws` と `.claude-aws.json` をコミットして配るのが簡単。
あるいは `~/.local/bin` 等に `claude-aws` を置いて PATH を通し、各プロジェクトに
`.claude-aws.json` だけ置く運用でもよい。

!!! warning "公開リポジトリには `.claude-aws.json` をコミットしない"
    `.claude-aws.json` には実 workspace ID (`wrkspc_...`) と AWS profile 名が入る。これらは
    クレデンシャルではない (利用には IAM 認証が別途必要) が、組織内部の識別子なので
    **公開リポジトリに置くと露出する**。

    - **private リポ**: コミットして配ってよい。
    - **public リポ**: コミットしない。次のいずれかにする:
        - `.gitignore` に `.claude-aws.json` を追加し、各自がローカルに置く
          (`.claude-aws.json.example` だけコミット)。
        - ファイルを使わず**環境変数**で渡す:
          `CLAUDE_AWS_PROFILE` / `CLAUDE_AWS_WORKSPACE_ID` / `CLAUDE_AWS_REGION`
          (launcher はこちらを優先して読む)。

    本キットのリポジトリ自体は `.claude-aws.json` を `.gitignore` 済み
    (`.claude-aws.json.example` のみ追跡)。

## 既知の制約

- **`claude` が PATH に必要** — launcher は最終的に `claude` を起動するため、Claude Code CLI
  本体がインストールされていること
- **AWS CLI v2 が必要** — SSO 検証に `aws sts get-caller-identity` / `aws sso login` を使う
- **Permission Set の権限が前提** — `ClaudeOperator-<team>` に
  `aws-external-anthropic:*` + `sts:GetWebIdentityToken` が含まれていること
  ([20 IAM Identity Center](20-iam-identity-center.md))。Permission Set を変更した直後は
  `aws sso logout && aws sso login` で短期 STS を取り直す
- **workspace のリージョン整合** — `region` は Claude Platform on AWS workspace が使える
  リージョンに合わせる

## トラブルシュート

| 症状 | 原因 | 対処 |
| ---- | ---- | ---- |
| `AWS SSO セッションが無効/期限切れ` の後ログインに失敗 | profile 設定ミス / 未登録 | `aws-config-setup.mjs` で `~/.aws/config` を整備 |
| `AccessDeniedException` (Claude 呼び出し) | Permission Set に invoke 権限が未反映 | `tofu apply` 後 `aws sso logout && aws sso login` |
| `claude コマンドが見つかりません` | Claude Code CLI 未インストール | Claude Code をインストール |
| workspace mismatch エラー | `workspaceId` / `region` 不一致 | `.claude-aws.json` を OpenTofu output と一致させる |
