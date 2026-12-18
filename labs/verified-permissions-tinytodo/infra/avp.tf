data "http" "policies" {
  url = "${local.tinytodo_raw}/policies.cedar"
}

locals {
  # AVP stores one static policy per statement. Drop comment lines, then split on ';'.
  # shortcut: breaks if a Cedar string literal holds ';' (TinyTodo's don't).
  uncommented = replace(data.http.policies.response_body, "/(?m)^\\s*//.*$/", "")
  statements  = [for s in split(";", local.uncommented) : "${trimspace(s)};" if trimspace(s) != ""]
}

resource "aws_verifiedpermissions_policy_store" "tinytodo" {
  description = "floci-labs tinytodo"
  validation_settings {
    mode = "STRICT"
  }
}

resource "aws_verifiedpermissions_schema" "tinytodo" {
  policy_store_id = aws_verifiedpermissions_policy_store.tinytodo.policy_store_id
  definition {
    value = file("${path.module}/../tinytodo.cedarschema.json")
  }
}

# Numbered like the "// Policy N" comments in policies.cedar.
resource "aws_verifiedpermissions_policy" "tinytodo" {
  for_each        = { for i, s in local.statements : tostring(i) => s }
  policy_store_id = aws_verifiedpermissions_policy_store.tinytodo.policy_store_id
  definition {
    static {
      description = "TinyTodo policy ${each.key}"
      statement   = each.value
    }
  }
  # STRICT mode validates each policy against the schema, so the schema goes first.
  depends_on = [aws_verifiedpermissions_schema.tinytodo]
}

resource "aws_verifiedpermissions_policy" "admin" {
  count           = var.admin_policy ? 1 : 0
  policy_store_id = aws_verifiedpermissions_policy_store.tinytodo.policy_store_id
  definition {
    static {
      description = "admin-omnipotence"
      statement   = "permit (principal in Team::\"admin\", action, resource in Application::\"TinyTodo\");"
    }
  }
  depends_on = [aws_verifiedpermissions_schema.tinytodo]
}
