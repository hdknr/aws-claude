# 概要とコンセプト

## 何のためのキットか

組織が Claude (Claude Code / Claude API) を業務で使うとき、典型的に次の課題が生じる:

- **API キーの配布と流出**: 個人ごとに API キーを配ると、流出・退職時の失効漏れ・課金分散が起きる
- **クレデンシャル配布**: 外部 SaaS のトークンを各メンバーに安全に渡す経路がない
- **監査と予算**: 誰がいつ Claude を呼んだか追えない / 課金が分散して把握できない

このキットは、これらを **AWS の標準サービス (IAM Identity Center + Secrets Manager +
Claude Platform on AWS)** で解決する構成を、OpenTofu で誰でも再現できる形にまとめたもの。

## 3 つの柱

### 1. Claude Platform on AWS (API キーレス)

Claude を **AWS の IAM 認証**で呼ぶ。`aws-external-anthropic` という AWS サービス名前空間に対し、
IAM ロールが `CreateInference` 等の権限を持つことで認可される。

- **API キー不要** — 流出リスクそのものが消える
- **課金は AWS 請求に集約** — 組織の予算管理に一本化
- **CloudTrail に記録** — 誰が・どの workspace を・いつ呼んだか監査可能
- デスクトップの Claude Code も、Lambda 等のサーバー側も、同じ経路で利用できる

### 2. IAM Identity Center 経由のクレデンシャル配布

メンバーへの配布ハードは **AWS SSO ログイン一本**にする。

- メンバーは `aws sso login` を **1 日 1 回**実行するだけ (MFA 必須、セッション既定 8h)
- ログインすると **短期 STS クレデンシャル**が発行され、期限切れで自動失効
- 永続的な API キーやアクセスキーをメンバーの PC に置かない

### 3. Secrets Manager によるシークレット集中管理

外部 SaaS のトークン等は **Secrets Manager が Source of Truth**。

- `/<project>/<team>/<name>` の命名でチーム単位に分離
- Permission Set の Resource ARN を `/<project>/<team>/*` に限定し、**他チームのシークレットは
  IAM が物理的に拒否**する
- メンバーは生キーを直接持たず、skill / CLI が呼び出し時にメモリ内で取得する

## 用語

| 用語 | 意味 |
| ---- | ---- |
| **Claude Platform on AWS** | Claude を AWS IAM 認証で呼ぶ仕組み (`aws-external-anthropic` 名前空間)。API キー不要 |
| **workspace** | Anthropic Console で発行する Claude Platform on AWS の課金/分離単位 (`wrkspc_...`) |
| **IAM Identity Center (IdC)** | AWS の SSO。旧称 AWS SSO。MFA・短期 STS・Permission Set を提供 |
| **Permission Set** | IdC が解決する IAM ロールの定義。利用者は `aws sso login` でこれを引き受ける |
| **team** | このキットでの分離スコープ単位。チーム・部門・プロジェクト・テナント等、組織の境界に合わせる |
| **launcher** | `bin/claude-aws`。Claude Code を Claude Platform on AWS 経路で起動するラッパー |

## 役割分担

| 関係者 | 担当 | 触らない |
| ------ | ---- | -------- |
| **管理者** | OpenTofu の apply / IdC のユーザー・グループ管理 / 新規シークレットの作成 (bootstrap) / 不正アクセス時の無効化 | チーム固有のトークン発行作業 (利用者の領分) |
| **利用者** | `aws sso login` (1日1回) / Claude Code 操作 / 外部 SaaS のトークン発行 / `secret-set` で自チームのシークレット投入 | IAM 設定 / 新規シークレット作成 / OpenTofu |
| **IAM Identity Center** | SSO 認証 + MFA / Permission Set → IAM ロール解決 / 短期 STS 発行 | (マネージド) |

詳細な責務境界は [管理者向け手順](50-admin-onboarding.md) と [利用者向けガイド](60-user-guide.md) を参照。
