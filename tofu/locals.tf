# リソース命名 / 派生値の共通定義。

locals {
  prefix = "${var.project_name}-"

  # Secrets Manager の prefix。シークレットは /<project_name>/<team>/<name> に置く。
  secrets_prefix = "/${var.project_name}"

  # team × secret の全組み合わせ (Secrets Manager の入れ物生成用)。
  team_secret_pairs = {
    for pair in flatten([
      for t in var.teams : [
        for s in var.secrets_per_team : {
          team = t
          name = s
          key  = "${t}/${s}"
        }
      ]
    ]) : pair.key => pair
  }

  # var.operator_assignments を for_each 可能な一意キーの flat map に変換する。
  operator_assignment_pairs = merge([
    for team, list in var.operator_assignments : {
      for a in list : "${team}:${a.principal_type}:${a.principal_id}" => {
        team           = team
        principal_id   = a.principal_id
        principal_type = a.principal_type
      }
    }
  ]...)
}
