#!/usr/bin/env bash
# TinyTodo's Cedar policies, decided by Floci's Amazon Verified Permissions instead of
# the in-process Rust authorizer. Terraform builds the policy store and the Cognito pool;
# this script asks the questions. Exits non-zero if any decision differs from TinyTodo's.
set -euo pipefail
cd "$(dirname "$0")"

export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}"
export AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}"
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
export AWS_ENDPOINT_URL="${AWS_ENDPOINT_URL:-http://localhost:4566}"
TF="${TF:-terraform}" # or TF=tofu

tf() { "$TF" -chdir=infra "$@"; }
apply() { tf apply -auto-approve -input=false -var "endpoint=$AWS_ENDPOINT_URL" "$@" >/dev/null; }
avp() { aws verifiedpermissions "$@"; }

echo "== 1. $TF apply: STRICT policy store, TinyTodo's schema and policies, Cognito pool"
tf init -input=false >/dev/null
apply
store=$(tf output -raw policy_store_id)
echo "   store $store, $(tf state list | grep -c 'aws_verifiedpermissions_policy\.') policies from policies.cedar"

fail=0
report() { # who action resource got expected why
  local mark="ok"; [ "$4" = "$5" ] || { mark="MISMATCH (TinyTodo said $5)"; fail=1; }
  printf '   %-7s %-11s %-22s %-6s %s  %s\n' "$1" "$2" "$3" "$4" "$mark" "$6"
}
check() { # user action resourceType resourceId expected why
  report "$1" "$2" "$3::\"$4\"" "$(avp is-authorized --policy-store-id "$store" \
    --principal "entityType=User,entityId=$1" \
    --action "actionType=Action,actionId=$2" \
    --resource "entityType=$3,entityId=$4" \
    --entities file://entities.json --query decision --output text)" "$5" "$6"
}

echo "== 2. The blog's session, as IsAuthorized requests"
check andrew CreateList Application TinyTodo ALLOW "policy 0: anyone may create a list"
check andrew GetList    List 0 ALLOW "policy 1: owner"
check andrew UpdateTask List 0 ALLOW "policy 1: owner toggles a task"
check aaron  GetList    List 0 ALLOW "policy 2: interns are in list-0-readers"
check aaron  UpdateTask List 0 DENY  "readers are not editors"
check kesha  GetList    List 0 DENY  "temp is not inside interns"
check emina  GetList    List 0 DENY  "no admin policy yet"

echo "== 3. STRICT mode rejects a policy that doesn't match the schema"
typo='{"static": {"statement": "permit (principal, action, resource is List) when { resource.ownr == principal };"}}'
if out=$(avp create-policy --policy-store-id "$store" --definition "$typo" 2>&1); then
  echo "   accepted (expected a ValidationException): $out"; fail=1
else
  echo "   rejected: $(echo "$out" | tail -1 | cut -c1-160)"
fi

echo "== 4. $TF apply -var admin_policy=true: no application change"
apply -var admin_policy=true
check emina GetList    List 0 ALLOW "admin team"
check emina DeleteList List 0 ALLOW "admin team"
check aaron DeleteList List 0 DENY  "interns are not admins"

echo "== 5. Signed in through Cognito: IsAuthorizedWithToken"
client=$(tf output -raw client_id)
tf output -raw token_entities > infra/token-entities.json
token_check() { # user action expected why
  local tok
  tok=$(aws cognito-idp initiate-auth --client-id "$client" --auth-flow USER_PASSWORD_AUTH \
    --auth-parameters "USERNAME=$1,PASSWORD=testtest" \
    --query AuthenticationResult.IdToken --output text)
  report "$1" "$2" 'List::"0"' "$(avp is-authorized-with-token --policy-store-id "$store" \
    --identity-token "$tok" \
    --action "actionType=Action,actionId=$2" \
    --resource "entityType=List,entityId=0" \
    --entities file://infra/token-entities.json --query decision --output text)" "$3" "$4"
}
token_check andrew UpdateTask ALLOW "policy 1: token sub is list 0's owner"
token_check aaron  GetList    ALLOW "policy 2: Cognito group interns"
token_check aaron  UpdateTask DENY  "readers are not editors"
token_check kesha  GetList    DENY  "temp is not inside interns"

[ "$fail" = 0 ] && echo "All decisions match TinyTodo." || { echo "Some decisions differ."; exit 1; }
