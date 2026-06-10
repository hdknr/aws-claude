output "tofu_state_bucket_name" {
  description = "OpenTofu state を格納する S3 bucket 名 (../backend.tf に設定する)。"
  value       = aws_s3_bucket.tofu_state.id
}

output "tofu_state_bucket_arn" {
  description = "state bucket の ARN。"
  value       = aws_s3_bucket.tofu_state.arn
}

output "deploy_role_arn" {
  description = "GitHub Actions が assume する deploy role の ARN (github_repo 未設定なら null)。"
  value       = var.github_repo == "" ? null : aws_iam_role.deploy[0].arn
}

output "github_oidc_provider_arn" {
  description = "GitHub Actions OIDC provider の ARN (github_repo 未設定なら null)。"
  value       = var.github_repo == "" ? null : aws_iam_openid_connect_provider.github[0].arn
}
