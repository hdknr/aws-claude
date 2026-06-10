# 利用者向けガイド

管理者から招待を受けた利用者が、Claude を AWS 経由で使い始めるための手順。
エンジニアでなくても進められるように書いてある。

## 必要なもの

- **AWS CLI v2** ([インストール手順](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html))
- **Node.js 20+** (`bin/*.mjs` ツールと launcher の実行に使う)
- **Claude Code CLI** ([インストール手順](https://docs.claude.com/en/docs/claude-code/))
- 管理者から受け取る 2 つの情報:
  - `~/.aws/config` 用の snippet
  - `.claude-aws.json` の中身

## 1. AWS 認証を初期登録する (初回のみ)

### 1-1. IdC アカウントの初期アクティベーション (利用者が行う手順)

管理者から **アクセスポータル URL**(`https://<org>.awsapps.com/start`)と
**ユーザー名 (= 多くはメールアドレス)** の案内を受け取ったら、利用者自身で次を行う。
これは AWS のアクセスポータルでの作業で、ターミナルや AWS CLI はまだ使わない。

> 下記は IdC が **「Send email OTP」+「サインイン時に MFA 登録を要求」** で構成されている
> 場合の標準フロー(本キットの推奨設定 / [管理者手順5](50-admin-onboarding.md#5-利用者を招待する-初回サインインの開通))。
> 画面の文言は時期により多少変わる。

1. ブラウザで **アクセスポータル URL** を開く。
2. **ユーザー名(メールアドレス)** を入力する。
3. メールボックスに **ワンタイムコード (OTP)** が届く。メールを開いて 6 桁前後のコードを確認する。
4. 画面に **OTP を入力**する(メール所有の確認)。
   - 初回は続けて **初期パスワードの設定**を求められる(届いたメールの「招待を受諾 / Accept
     invitation」リンク経由の場合も同様にパスワード設定に進む)。
5. **MFA デバイスを登録**する。認証アプリ(Authenticator / 1Password 等)で QR コードを
   読み取り、表示された数字コードを入力する(パスキー / セキュリティキーを選べる場合もある)。
6. 登録が完了すると **アクセスポータル**が表示され、割り当てられたアカウント / ロール
   (`ClaudeOperator-<team>`)が並ぶ。ここまで来れば初期アクティベーションは完了。

!!! tip "メール (OTP / 招待) が届かないとき"
    迷惑メールフォルダを確認しても無ければ、管理者に **ワンタイムパスワードの再発行**
    (IdC Console > Users > Reset password → Generate a one-time password)を依頼する。
    管理者が発行した OTP を別経路(社内チャット等)で受け取り、上記 4 以降と同様に
    パスワード設定 + MFA 登録を行う。

> 外部 IdP (Okta / 社内 AD 等) 連携の組織では、この手順ではなく **その IdP のログイン**を使う
> (パスワード・MFA は IdP 側の管理)。不明なら管理者に確認する。

最後に、管理者から **`~/.aws/config` 用 snippet** と **`.claude-aws.json` の中身**を受け取る
(次の手順で使う。どちらにも生のクレデンシャルは含まれない)。

### 1-2. `~/.aws/config` に snippet を取り込む

管理者から受け取った snippet を一時ファイルに保存し、付属ツールで安全に追記する:

```bash
# snippet.txt に貼り付けて保存してから
node bin/aws-config-setup.mjs --snippet-file snippet.txt
```

ツールが既存の `~/.aws/config` をバックアップし、重複を検出し、`aws configure list-profiles`
で取り込み結果を確認する。snippet は profile 名 / start URL / アカウント ID / ロール名のみで、
**生のクレデンシャルは含まれない**。

取り込まれる内容の例:

```ini
[profile claude-aws-platform]
sso_session = claude-aws
sso_account_id = 123456789012
sso_role_name = ClaudeOperator-platform
region = us-east-1
output = json

[sso-session claude-aws]
sso_start_url = https://acme.awsapps.com/start
sso_region = us-east-1
sso_registration_scopes = sso:account:access
```

### 1-3. snippet の各フィールドと、その裏のプロビジョニング

snippet の各行は「AWS 側で何がプロビジョニングされているか」を指している。値の出どころを
理解しておくと、ログインできないときの切り分けが速い。

| フィールド | 例 | 意味 | どこで決まるか (プロビジョニング元) |
| ---------- | -- | ---- | ----------------------------------- |
| `sso_start_url` | `https://acme.awsapps.com/start` | IdC アクセスポータル URL。ログイン時にブラウザで開く入口 | **IdC インスタンス有効化**時に割り当て。サブドメインは IdC Console > Settings で設定。snippet には管理者が `tofu` の `sso_start_url` に入れた値が入る |
| `sso_region` | `us-east-1` | IdC インスタンスの home region | IdC を有効化したリージョン (`tofu` の `sso_region`) |
| `sso_session` | `claude-aws` | ローカル `~/.aws/config` 上の sso-session 設定名 (任意のラベル) | snippet 生成時に `project_name` から命名 |
| `sso_registration_scopes` | `sso:account:access` | SSO の OIDC クライアント登録スコープ | 固定値 |
| `sso_account_id` | `123456789012` | ロールが割り当てられている **AWS アカウント** | スタックを apply したアカウント。Account Assignment の割り当て先 ([手順3](50-admin-onboarding.md#3-利用者を-permission-set-に割り当てる)) |
| `sso_role_name` | `ClaudeOperator-platform` | 引き受ける **Permission Set 名** | `tofu` が作る `aws_ssoadmin_permission_set`（[手順2](50-admin-onboarding.md#2-メインスタックを-apply-する)）。ただし実際に選べるのは **あなたが Assignment 済みのときだけ** |
| `region` | `us-east-1` | ログイン後の API 呼び出しリージョン (Claude Platform / Secrets Manager) | `tofu` の `region` |
| `output` | `json` | CLI の出力形式 | 固定 |

### 1-4. snippet が機能する前提 (プロビジョニング済みであるべきもの)

この snippet でログインできるためには、管理者側で次が**すべて**揃っている必要がある。
1 つでも欠けると `aws sso login` 自体は通っても**ロールの短期クレデンシャルが取得できない**:

1. **IdC インスタンス有効化 + アクセスポータル URL**（Console、IaC 不可）→ `sso_start_url` / `sso_region`
2. **Permission Set 作成**（`tofu apply`、[手順2](50-admin-onboarding.md#2-メインスタックを-apply-する)）→ `sso_role_name`
3. **Account Assignment**: あなた本人 (または所属グループ) が、当該アカウントのその Permission Set に
   割り当て済み（`operator_assignments` / `team_groups`、[手順3](50-admin-onboarding.md#3-利用者を-permission-set-に割り当てる)）。
   **これが無いと `sso_role_name` がログイン時の選択肢に出ず、role credentials を取れない**
4. **ユーザーの有効化 + MFA 登録**（[手順5](50-admin-onboarding.md#5-利用者を招待する-初回サインインの開通)）

> 「ログインは成功するのに権限が無い/ロールが見えない」ときは、ほぼ **3 (Assignment)** が
> 未設定。管理者に該当 team への割り当てを依頼する。

## 2. ログインする (1 日 1 回)

```bash
aws sso login --profile claude-aws-platform
```

ブラウザが開き MFA を求められる。成功すると短期クレデンシャルが発行され、既定 8 時間有効。
**1 つの `sso-session` を共有**しているので、複数チームを兼務していてもログインは 1 回で済む。

??? note "`aws sso login` の裏で起きていること (短期クレデンシャルのプロビジョニング)"
    1. profile の `sso_session` から `sso_start_url` を読み、ブラウザでアクセスポータルを開く
       (OIDC の device authorization フロー)。
    2. ブラウザで IdC にサインイン (初回は MFA)。成功すると CLI が **SSO アクセストークン**を
       受け取り `~/.aws/sso/cache` にキャッシュする (有効期間内は再ログイン不要)。
    3. AWS コマンドを実行すると、CLI が SSO の `GetRoleCredentials` を
       (`sso_account_id`, `sso_role_name`) に対して呼び、**短期 STS クレデンシャル**を取得する
       (Permission Set の session_duration まで有効、既定 8h)。
    4. その短期クレデンシャルで AWS API を呼ぶ。Claude Platform on AWS へは SigV4 署名で届く。

    永続的なアクセスキーは一切ローカルに保存されない。発行されるのは期限付きの
    assumed-role クレデンシャルだけで、期限が切れたら再ログインする。

状態確認:

```bash
node bin/sso-check.mjs
# OK
# Account: 123456789012
# ARN: arn:aws:sts::123456789012:assumed-role/AWSReservedSSO_ClaudeOperator-platform_a1b2c3/you
```

`ARN` の `AWSReservedSSO_<Permission Set 名>_<ハッシュ>` は、IdC が Permission Set から
自動生成した IAM ロールを assume できている証拠。`NEEDS_LOGIN` が出たら `aws sso login` を
やり直す。

## 3. Claude を AWS 経由で起動する

プロジェクトに `.claude-aws.json` を置く (管理者から受け取った中身):

```json
{
  "profile": "claude-aws-platform",
  "region": "us-east-1",
  "workspaceId": "wrkspc_xxxxxxxxxxxxxxxxxxxxxxxx",
  "team": "platform"
}
```

launcher で起動:

```bash
./bin/claude-aws
# Claude Platform on AWS で起動します (profile=..., workspace=wrkspc_...)
```

SSO が切れていれば launcher が自動でログインを促す。以降は通常の Claude Code と同じ。
**個人アカウントで使いたいときは生の `claude`** を起動すればよい (経路が分かれる)。

## 4. シークレットを扱う (使う場合のみ)

### 投入・更新

外部 SaaS のトークンを自チームのシークレットに安全に投入する:

```bash
node bin/secret-set.mjs --team platform --name github --keys token
#   token: ****************   ← 伏字で入力、Enter で確定
# UPDATED
```

値は伏字入力で、画面・端末履歴・Claude のセッションに**一切残らない**。

### 点検 (マスク表示)

```bash
node bin/secret-get.mjs --team platform --name github
# token: ghp_****
```

生キーは表示されない。「設定済みか」「いつ誰が更新したか」だけを確認できる。

> `.claude-aws.json` に `team` を書いておけば `--team` は省略できる。

## よくある質問

**Q. 生の `claude` と `./bin/claude-aws` の違いは?**
A. `claude` は個人の Anthropic アカウント (`/login`)。`claude-aws` は組織の AWS 経由
(IAM 認証・API キー不要・AWS 課金・CloudTrail 監査)。機能は同じ。

**Q. 他チームのシークレットは見られる?**
A. 見られない。IAM が Resource ARN で物理的に拒否する。profile を取り違えても安全。

**Q. ログインは毎回必要?**
A. セッションは既定 8 時間。1 日 1 回 `aws sso login` すれば日中は維持される。

**Q. 新しいシークレット種別を追加したい**
A. 管理者に依頼する。入れ物の作成は管理者の `tofu apply` 経由 (利用者は既存値の更新まで)。
