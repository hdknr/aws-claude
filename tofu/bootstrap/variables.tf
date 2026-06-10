variable "org_name" {
  description = "組織名 (リソースタグの Owner)。例: acme"
  type        = string
}

variable "project_name" {
  description = "スタックの論理名 (タグ / deploy role 名のプレフィックス)。"
  type        = string
  default     = "claude-aws"
}

variable "region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "tofu_state_bucket_name" {
  description = "OpenTofu state を格納する S3 bucket 名 (グローバル一意)。例: acme-claude-aws-tofu-state"
  type        = string
}

variable "github_repo" {
  description = <<-EOT
    GitHub Actions から OpenTofu を回す場合の対象リポジトリ (owner/repo)。
    空なら GitHub OIDC provider / deploy role を作らない (ローカル運用のみ)。
  EOT
  type        = string
  default     = ""
}
