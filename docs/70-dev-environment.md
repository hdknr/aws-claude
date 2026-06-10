# 開発環境

利用者・管理者が手元で `git` / `aws` CLI / `tofu` (OpenTofu) / Claude Code / Node を回すための
環境方針。

## OS 選択

| OS | 推奨度 | 補足 |
| -- | :----: | ---- |
| macOS | ◎ | 標準 |
| Linux (Ubuntu 等) | ◎ | CI と同じ環境で再現性が高い |
| **Windows + WSL2** | ◎ | Windows 利用者は WSL2 を使う (後述) |
| Windows native (PowerShell / Git Bash) | ✕ | 非推奨。動作はするが安定運用に不向き |

スクリプト・OpenTofu 設定は Unix (bash + Linux パス) 前提。Windows 利用者は WSL2 で他メンバーと
同じ環境を共有する。

## 必須ツール

| ツール | 用途 | 備考 |
| ------ | ---- | ---- |
| AWS CLI v2 | SSO ログイン / Secrets / STS | `aws sso login` を多用 |
| Node.js 20+ | `bin/*.mjs` と launcher | 依存パッケージ不要 (Node 標準のみ) |
| Claude Code CLI | Claude 利用 | launcher が起動する本体 |
| OpenTofu 1.9+ | インフラ管理 (管理者のみ) | `tofu` コマンド |
| jq | output の取り出し (管理者のみ) | `tofu output -json ... | jq` |

### Windows (WSL2) セットアップ例

```bash
sudo apt update && sudo apt install -y git jq curl unzip

# AWS CLI v2
curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
unzip awscliv2.zip && sudo ./aws/install

# OpenTofu (管理者のみ)
curl -fsSL https://get.opentofu.org/install-opentofu.sh | sh -s -- --install-method standalone

# Node 20+ (nvm 経由)
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.7/install.sh | bash
. ~/.nvm/nvm.sh && nvm install 20

# Claude Code は https://docs.claude.com/en/docs/claude-code/ を参照
```

リポは **WSL2 のホーム配下に clone** する (`/mnt/c/...` は I/O が遅い)。

## ツールは依存ゼロ

`bin/` 配下の `.mjs` と launcher は **Node 標準ライブラリのみ**で動く。`npm install` は不要。
`node bin/<script>.mjs` でそのまま実行できる。

## AWS 認証

このキットの利用者は **アクセスキーを使わず SSO のみ**を使う:

```bash
aws sso login --profile <project>-<team>
```

`~/.aws/credentials` に長期キーを置く運用 (`aws configure`) は推奨しない。短期 STS が
自動失効するため、SSO の方が安全。

## native Windows でやってよいこと

コードや secrets に触れない作業は Windows 側で問題ない:

- ドキュメント閲覧
- 外部 SaaS の管理画面操作 (トークン発行など)
- AWS Console
- クライアントアプリ (Slack / Office 等)

## 関連

- [Claude Platform on AWS launcher](40-claude-platform-launcher.md)
- [利用者向けガイド](60-user-guide.md)
