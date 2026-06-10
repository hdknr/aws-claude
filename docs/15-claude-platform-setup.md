# Claude Platform on AWS の有効化と利用開始

Claude Platform on AWS を**初めて有効化**してから、利用者がデスクトップで**実際に Claude を
呼べるようになる**までの一連の手順。

> Claude Platform on AWS は Anthropic 運用の Claude API を **AWS 認証 (IAM) + AWS Marketplace
> 課金**で使う仕組み。リクエストは Anthropic の API に直接届くので、モデル・機能・リリース時期は
> 通常の Claude API と同じ。API キーは不要 (SigV4/IAM 認証経路の場合)。

## 全体の流れ

| フェーズ | 主体 | 概要 |
| -------- | ---- | ---- |
| 1. アカウント有効化 | 管理者 | AWS Console でサインアップ → Anthropic 組織作成 → workspace ID 取得 |
| 2. workspace をスタックに設定 | 管理者 | `tofu` の `claude_workspace_id` に設定して apply |
| 3. 権限の確認 | 管理者 | Permission Set が invoke + STS web identity 権限を持つことを確認 |
| 4. 利用者の利用開始 | 利用者 | `aws sso login` → `./bin/claude-aws` → `/status` で確認 |

---

## フェーズ 1: アカウントの有効化 (管理者)

AWS 公式手順は 4 ステップ ([Set up your account](https://docs.aws.amazon.com/claude-platform/latest/userguide/setup.html))。

!!! note "新しい Anthropic 組織が作られる"
    AWS Console からのサインアップは、**AWS アカウントに紐づく新しい Anthropic 組織**を
    プロビジョニングする。会社が既に持つ Anthropic 組織 (Claude Enterprise 等) とは別物で、
    API キー・workspace・Console 設定は引き継がれない。課金は AWS Marketplace 経由。

### Step 1: AWS Console でサインアップ

1. [AWS Console](https://console.aws.amazon.com/) で **Claude Platform on AWS** サービスページを開く
2. **Sign up** → **Continue** を選ぶ
3. **Sign-up in progress** バナーが出る。AWS が Marketplace サブスクリプションを処理する間
   (数分) ページを離れない。完了すると自動でリダイレクトされる

!!! warning "OutboundWebIdentityFederation の有効化"
    このサインアップで、アカウントレベルの **STS Web Identity Federation (Outbound)** が
    有効化される (Claude Platform SDK が IAM identity を OIDC token に変換するために必須)。
    `Sign-up failed: Failed to enable OutboundWebIdentityFederation` という赤いバナーが出たら、
    伝播待ちなので **もう一度 Continue** を押す。

### Step 2: Anthropic 組織のセットアップ

1. リダイレクト先 (`platform.claude.com/partner-signup`) で**組織オーナーのメールアドレス**を入力 → **Get started**
2. そのメールに届くセットアップリンクを開く (別アカウントでサインイン中なら **Log out and continue**)
3. 組織情報フォーム (組織名・種別・国・用途) を埋めて **Complete setup**

### Step 3: workspace ID をメモする

サインアップ時に**デフォルト workspace が自動作成**される。AWS Console の
**Claude Platform on AWS → Workspaces**、または Claude Console で確認できる。
形式は `wrkspc_` + 英数字 (例: `wrkspc_01ABCDEFGHIJKLMN`)。**これをフェーズ 2 で使う**。

> workspace はリージョンに紐づく。追加 workspace はリージョンごとに作れる。

### Step 4: Claude Console にサインイン (任意・管理用)

Claude Console (使用量確認・API キー管理等) は AWS IAM 経由でフェデレーションされる:

1. `aws-external-anthropic:AssumeConsole` 権限を持つ IAM ロールを assume する
2. サービスページの **Sign in** を押す → JWT が発行され `platform.claude.com` にリダイレクト
3. 初回はメールアドレスを聞かれる (Console ユーザーが just-in-time で作られる)

---

## フェーズ 2: workspace をスタックに設定 (管理者)

取得した workspace ID を OpenTofu に設定して apply する:

```hcl
# tofu/terraform.tfvars
claude_workspace_id = "wrkspc_01ABCDEFGHIJKLMN"
region              = "us-east-1"   # workspace のリージョンに合わせる
```

```bash
cd tofu && tofu apply
```

これで Permission Set (`ClaudeOperator-<team>`) がこの workspace ARN への invoke を許可する。
スタック全体の手順は [管理者向けオンボーディング手順](50-admin-onboarding.md) を参照。

---

## フェーズ 3: 権限の確認 (管理者)

Permission Set には次が含まれている必要がある (本キットの `tofu/iam-identity-center.tf` が付与済み。
[IAM Identity Center](20-iam-identity-center.md) 参照):

| 権限 | 用途 |
| ---- | ---- |
| `aws-external-anthropic:CreateInference` ほか invoke 系 | Claude へのリクエスト (workspace ARN 限定) |
| `sts:GetWebIdentityToken` / `sts:TagGetWebIdentityToken` | IAM identity → OIDC token 変換 (Outbound Web Identity Federation) |

ARN 形式: `arn:aws:aws-external-anthropic:<region>:<account-id>:workspace/<workspace-id>`。
IAM アクションの一覧は [IAM action reference](https://platform.claude.com/docs/en/api/claude-platform-on-aws-iam-actions) を参照。

---

## フェーズ 4: 利用者の利用開始

### 認証方式は 2 つ

| 方式 | 内容 | 本キットの既定 |
| ---- | ---- | -------------- |
| **A. AWS 認証 (SigV4)** | 標準の AWS クレデンシャルチェーン (env / `~/.aws/credentials` / IAM ロール / **SSO**) でリクエストに署名。API キー不要 | ✅ こちらを使う (`bin/claude-aws` + `aws sso login`) |
| **B. workspace API キー** | AWS Console の **Claude Platform on AWS → API keys** で発行した長期キーを `ANTHROPIC_AWS_API_KEY` に設定。フェデレーション管理が不要な場合向け | (任意。SigV4 より優先される) |

本キットは **方式 A (SSO + SigV4)** を前提に設計している (短期 STS で自動失効、CloudTrail 監査)。

### 起動

```bash
# 1. ログイン (1日1回 / MFA)
aws sso login --profile <project>-<team>

# 2. Claude Platform on AWS 経路で起動
./bin/claude-aws
```

launcher が次の env をセットして `claude` を起動する ([launcher 詳細](40-claude-platform-launcher.md)):

| env | 値 | 必須 |
| --- | -- | :--: |
| `CLAUDE_CODE_USE_ANTHROPIC_AWS` | `1` | ✅ |
| `ANTHROPIC_AWS_WORKSPACE_ID` | `wrkspc_...` (`anthropic-workspace-id` ヘッダで送出) | ✅ |
| `AWS_REGION` | workspace のリージョン。base URL はここから自動計算 | ✅ |
| `ANTHROPIC_AWS_BASE_URL` | `https://aws-external-anthropic.<region>.api.aws` | 省略可 (override 用) |

### 動作確認

Claude Code 内で `/status` を実行し、resolved provider が Claude Platform on AWS になっていること、
workspace ID / region が表示されることを確認する。

---

## トラブルシュート

| 症状 | 原因 | 対処 |
| ---- | ---- | ---- |
| `403 Forbidden` / `AccessDenied` が毎回 | IAM プリンシパルに invoke 権限が無い | Permission Set の `aws-external-anthropic:*` を確認。Permission Set 変更直後は `aws sso logout && aws sso login` |
| missing-workspace エラー | `ANTHROPIC_AWS_WORKSPACE_ID` 未設定 | `.claude-aws.json` の `workspaceId` を確認 (workspace ID は AWS クレデンシャルからは推測されない) |
| リクエストが `api.anthropic.com` に行く | `CLAUDE_CODE_USE_ANTHROPIC_AWS` 未設定、または Bedrock/Foundry が優先 | `=1` を設定。`CLAUDE_CODE_USE_BEDROCK` / `CLAUDE_CODE_USE_FOUNDRY` が設定済みなら unset (これらが優先される) |
| サインアップ時 `Failed to enable OutboundWebIdentityFederation` | STS 有効化の伝播待ち | **Continue** をもう一度押す |
| SSO セッションが途中で切れる | 短期 STS の期限切れ | `settings.json` に `"awsAuthRefresh": "aws sso login --profile <profile>"` を設定すると自動再ログイン |

## モデルの固定 (チーム配布時の推奨)

Claude Platform on AWS は通常の Claude API と同じモデル ID を使う。`opus` / `sonnet` /
`haiku` / `fable` エイリアスは Claude Code の既定にフォールバックし、最新リリースに遅れることが
ある。チーム配布時はモデル ID を明示固定するとリリースで全員が一斉に動かない:

```bash
export ANTHROPIC_DEFAULT_OPUS_MODEL=claude-opus-4-7
export ANTHROPIC_DEFAULT_SONNET_MODEL=claude-sonnet-4-6
export ANTHROPIC_DEFAULT_HAIKU_MODEL=claude-haiku-4-5
```

## 参考

- [Claude Platform on AWS — Set up your account](https://docs.aws.amazon.com/claude-platform/latest/userguide/setup.html)
- [Claude Code on Claude Platform on AWS](https://code.claude.com/docs/en/claude-platform-on-aws)
- [Claude Platform on AWS — IAM action reference](https://platform.claude.com/docs/en/api/claude-platform-on-aws-iam-actions)
