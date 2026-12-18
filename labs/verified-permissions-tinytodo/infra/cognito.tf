# TinyTodo's users and teams as a Cognito user pool, so a signed-in user's ID token can
# stand in for the principal. Teams map to Cognito groups.
locals {
  memberships = {
    andrew = ["admin", "temp"]
    aaron  = ["interns"]
    kesha  = ["temp"]
    emina  = ["admin"]
  }
  pairs = merge([for u, gs in local.memberships : { for g in gs : "${u}/${g}" => { user = u, group = g } }]...)
}

resource "aws_cognito_user_pool" "tinytodo" {
  name = "tinytodo"
  password_policy {
    minimum_length    = 8
    require_lowercase = false
    require_numbers   = false
    require_symbols   = false
    require_uppercase = false
  }
}

resource "aws_cognito_user_pool_client" "cli" {
  name                = "tinytodo-cli"
  user_pool_id        = aws_cognito_user_pool.tinytodo.id
  explicit_auth_flows = ["ALLOW_USER_PASSWORD_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"]
}

resource "aws_cognito_user_group" "team" {
  for_each     = toset(["admin", "interns", "temp"])
  name         = each.key
  user_pool_id = aws_cognito_user_pool.tinytodo.id
}

resource "aws_cognito_user" "user" {
  for_each     = local.memberships
  user_pool_id = aws_cognito_user_pool.tinytodo.id
  username     = each.key
  password     = var.user_password
}

resource "aws_cognito_user_in_group" "member" {
  for_each     = local.pairs
  user_pool_id = aws_cognito_user_pool.tinytodo.id
  username     = aws_cognito_user.user[each.value.user].username
  group_name   = aws_cognito_user_group.team[each.value.group].name
}

resource "aws_verifiedpermissions_identity_source" "cognito" {
  policy_store_id       = aws_verifiedpermissions_policy_store.tinytodo.policy_store_id
  principal_entity_type = "User"
  configuration {
    cognito_user_pool_configuration {
      user_pool_arn = aws_cognito_user_pool.tinytodo.arn
      client_ids    = [aws_cognito_user_pool_client.cli.id]
      group_configuration {
        group_entity_type = "Team"
      }
    }
  }
  depends_on = [aws_verifiedpermissions_schema.tinytodo]
}
