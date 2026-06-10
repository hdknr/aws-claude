# プロバイダ定義。
#
# - 主リージョン (var.region): Claude Platform on AWS / Secrets Manager を置く。
# - IAM Identity Center (SSO Admin / Identity Store) は IdC インスタンスの home region
#   でしか API を叩けないため、別 alias プロバイダ (aws.identity_center) を用意する。
#   多くの組織で IdC home region は us-east-1。異なる場合は var.sso_region を変更する。

terraform {
  required_version = ">= 1.9.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.70"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = var.project_name
      ManagedBy = "opentofu"
      Owner     = var.org_name
    }
  }
}

provider "aws" {
  alias  = "identity_center"
  region = var.sso_region

  default_tags {
    tags = {
      Project   = var.project_name
      ManagedBy = "opentofu"
      Owner     = var.org_name
    }
  }
}

data "aws_caller_identity" "current" {}
