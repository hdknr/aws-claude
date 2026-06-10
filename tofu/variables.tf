# =============================================================================
# 入力変数 — 任意の組織が自分の値に差し替えてオンボーディングできるように設計。
# 最低限 var.org_name / var.claude_workspace_id を設定すれば動く。
# サンプル値は terraform.tfvars.example を参照。
# =============================================================================

variable "org_name" {
  description = "組織名 (リソースタグの Owner に使う任意の短い slug)。例: acme"
  type        = string
}

variable "project_name" {
  description = <<-EOT
    このスタックの論理名。リソース名プレフィックス / Secrets Manager の prefix
    (/<project_name>/...) / Permission Set 名の元になる。英小文字・数字・ハイフン。
  EOT
  type        = string
  default     = "claude-aws"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]*$", var.project_name))
    error_message = "project_name は英小文字・数字・ハイフンのみ。"
  }
}

variable "region" {
  description = "主リージョン。Claude Platform on AWS と Secrets Manager を置く。"
  type        = string
  default     = "us-east-1"
}

variable "sso_region" {
  description = "IAM Identity Center インスタンスの home region (SSO Admin API の呼び出し先)。"
  type        = string
  default     = "us-east-1"
}

variable "claude_workspace_id" {
  description = <<-EOT
    Claude Platform on AWS の workspace ID (wrkspc_...)。
    Anthropic Console > Claude Platform on AWS で発行した workspace の ID を指定する。
    Permission Set はこの workspace ARN のみに invoke を許可する。
  EOT
  type        = string

  validation {
    condition     = can(regex("^wrkspc_", var.claude_workspace_id))
    error_message = "claude_workspace_id は wrkspc_ で始まる ID を指定する。"
  }
}

variable "teams" {
  description = <<-EOT
    クレデンシャル/シークレットのスコープ単位。チーム・部門・プロジェクト・テナント等、
    組織の分離境界に合わせた slug の list。各 team につき Permission Set が 1 つ作られ、
    Secrets Manager のアクセスは /<project_name>/<team>/* に物理的に限定される。
    単一チームで使うなら ["default"] のままで良い。
  EOT
  type        = list(string)
  default     = ["default"]

  validation {
    condition     = alltrue([for t in var.teams : can(regex("^[a-z0-9][a-z0-9-]*$", t))])
    error_message = "team slug は英小文字・数字・ハイフンのみ。"
  }
}

variable "secrets_per_team" {
  description = <<-EOT
    各 team に用意するシークレットの論理名 list。
    /<project_name>/<team>/<name> という空の入れ物 (placeholder) を作る。実値は
    管理者 / 利用者が後から投入する (OpenTofu は値を上書きしない)。
    Claude 利用だけが目的でシークレット配布が不要なら [] にする。
  EOT
  type        = list(string)
  default     = []
}

variable "shared_secrets" {
  description = <<-EOT
    全チーム横断の管理者専用シークレットの論理名 list。
    /<project_name>/_shared/<name> に作る。team Permission Set からは見えない
    (= 管理者だけが扱う) ため、組織共通の API キー等を置く用途。
  EOT
  type        = list(string)
  default     = []
}

variable "operator_assignments" {
  description = <<-EOT
    どの IdC プリンシパル (USER / GROUP) を、どの team の Permission Set に割り当てるか。
    team -> [{ principal_id, principal_type }] の map。
    principal_id は Identity Store の USER / GROUP の GUID。
    principal_type は "USER" または "GROUP"。
    空なら Permission Set だけ作られ、割り当ては未設定 (誰がどのチームかは組織固有のため)。
  EOT
  type = map(list(object({
    principal_id   = string
    principal_type = string
  })))
  default = {}
}

variable "permission_set_prefix" {
  description = "team Permission Set 名のプレフィックス。<prefix><team> が Permission Set 名。"
  type        = string
  default     = "ClaudeOperator-"
}

variable "session_duration" {
  description = "Permission Set のセッション有効期間 (ISO8601 duration)。既定 8 時間。"
  type        = string
  default     = "PT8H"
}

variable "identity_store_groups" {
  description = <<-EOT
    Identity Store に作成するグループの list。team への割り当ては var.team_groups で行う。
    ID ソースが「Identity Center ディレクトリ」のときのみ作成可能 (外部 IdP 連携時は空に)。
  EOT
  type = list(object({
    display_name = string
    description  = optional(string, "")
  }))
  default = []
}

variable "identity_store_users" {
  description = <<-EOT
    Identity Store に作成するユーザーの list。ID ソースが「Identity Center ディレクトリ」の
    ときのみ作成可能。作成後、各ユーザーは招待メールから初期パスワード設定 + MFA 登録を行う。
  EOT
  type = list(object({
    user_name    = string
    display_name = string
    given_name   = string
    family_name  = string
    email        = string
  }))
  default = []
}

variable "group_memberships" {
  description = "グループ名 -> [ユーザー名, ...] の map。identity_store_groups / _users の値を参照する。"
  type        = map(list(string))
  default     = {}
}

variable "team_groups" {
  description = <<-EOT
    このスタックで作った Identity Store グループを team の Permission Set に割り当てる。
    team -> [group_display_name, ...] の map。group は identity_store_groups に含めること。
    既存プリンシパルの GUID を直接指定する var.operator_assignments とは独立 (併用可)。
  EOT
  type        = map(list(string))
  default     = {}
}

variable "sso_start_url" {
  description = <<-EOT
    IdC のアクセスポータル URL (https://<id>.awsapps.com/start)。
    aws_config_snippets output (利用者へ配る ~/.aws/config の雛形) の生成に使う。
    空でも apply は通る (snippet 内が空欄になるだけ)。
  EOT
  type        = string
  default     = ""
}
