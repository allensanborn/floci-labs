output "policy_store_id" {
  value = aws_verifiedpermissions_policy_store.tinytodo.policy_store_id
}

output "client_id" {
  value = aws_cognito_user_pool_client.cli.id
}

# entities.json again, for token requests. AVP names a Cognito principal
# "<user-pool-id>|<sub>" and a Cognito group "<user-pool-id>|<group>", so list 0's owner and
# the team shared as reader use those IDs. The principal itself comes from the token.
locals {
  pool = aws_cognito_user_pool.tinytodo.id
  ref  = { for k in ["list-0-readers", "list-0-editors"] : k => { entityType = "Team", entityId = k } }
  app  = { entityType = "Application", entityId = "TinyTodo" }
}

output "token_entities" {
  value = jsonencode({
    entityList = [
      { identifier = local.app },
      { identifier = local.ref["list-0-readers"], parents = [local.app] },
      { identifier = local.ref["list-0-editors"], parents = [local.app] },
      { identifier = { entityType = "Team", entityId = "${local.pool}|temp" }, parents = [local.app] },
      { identifier = { entityType = "Team", entityId = "${local.pool}|admin" }, parents = [local.app] },
      { identifier = { entityType = "Team", entityId = "${local.pool}|interns" },
      parents = [local.app, { entityType = "Team", entityId = "${local.pool}|temp" }, local.ref["list-0-readers"]] },
      {
        identifier = { entityType = "List", entityId = "0" }
        parents    = [local.app]
        attributes = {
          name    = { string = "Cedar blog post" }
          owner   = { entityIdentifier = { entityType = "User", entityId = "${local.pool}|${aws_cognito_user.user["andrew"].sub}" } }
          readers = { entityIdentifier = local.ref["list-0-readers"] }
          editors = { entityIdentifier = local.ref["list-0-editors"] }
          tasks   = { set = [] }
        }
      },
    ]
  })
}
