# AWS + Claude オンボーディングキット

任意の組織が **Claude Platform on AWS** を使い、**AWS IAM Identity Center (SSO) 経由で
クレデンシャルを配布**する仕組みを、OpenTofu で再現可能にしたツールキット。

特定の企業・ドメインに依存しない汎用構成で、自組織の値 (workspace ID / 組織名 / チーム構成)
を差し替えるだけでオンボーディングできる。

## このキットが解決すること

| 課題 | このキットの解 |
| ---- | -------------- |
| Claude を組織で使うと API キーが配布・流出しやすい | **Claude Platform on AWS の IAM 統合**。API キー不要。AWS IAM ロールで認可し、課金は AWS 請求に集約、呼び出しは CloudTrail に記録 |
| 各メンバーへのクレデンシャル配布が手作業で危険 | **AWS SSO ログイン一本**。`aws sso login` を 1 日 1 回するだけ。短期 STS で自動失効 |
| チーム間でシークレットを分離したい | **Secrets Manager + Permission Set**。`/<project>/<team>/*` を IAM の Resource ARN で物理遮断 |
| デスクトップから Claude Code を AWS 経由で使いたい | **launcher (`bin/claude-aws`)**。SSO 確認 → env 設定 → `claude` 起動を opt-in で |

## 全体像

![全体像](assets/images/overview.png)

## ドキュメント

1. [概要とコンセプト](00-overview.md)
2. [アーキテクチャ](10-architecture.md)
3. [Claude Platform on AWS の有効化と利用開始](15-claude-platform-setup.md)
4. [IAM Identity Center / Permission Set](20-iam-identity-center.md)
5. [Secrets Manager とシークレット配布](30-secrets-manager.md)
6. [Claude Platform on AWS launcher](40-claude-platform-launcher.md)
7. [管理者向けオンボーディング手順](50-admin-onboarding.md)
8. [利用者向けガイド](60-user-guide.md)
9. [開発環境](70-dev-environment.md)

## リポジトリ構成

```
.
├── tofu/                 # OpenTofu スタック
│   ├── *.tf              # メインスタック (Permission Set / Secrets Manager)
│   ├── bootstrap/        # state backend bucket + (任意) GitHub OIDC
│   ├── backend.tf.example
│   └── terraform.tfvars.example
├── bin/                  # 配布する CLI / launcher
│   ├── claude-aws        # Claude Platform on AWS launcher
│   ├── aws-config-setup.mjs
│   ├── sso-check.mjs
│   ├── secret-get.mjs
│   └── secret-set.mjs
└── docs/                 # 本ドキュメント
```
