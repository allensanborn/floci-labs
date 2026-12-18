#!/usr/bin/env bash
# TinyTodo's Cedar policies, decided by Floci's Amazon Verified Permissions instead of
# the in-process Rust authorizer. Exits non-zero if any decision differs from TinyTodo's.
set -euo pipefail
cd "$(dirname "$0")"

export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}"
export AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}"
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
export AWS_ENDPOINT_URL="${AWS_ENDPOINT_URL:-http://localhost:4566}"

# Pinned so the expected decisions below stay true.
TINYTODO_REF=99280344d5500be00940102033053cfdaee29a86
RAW="https://raw.githubusercontent.com/cedar-policy/cedar-examples/$TINYTODO_REF/tinytodo"

avp() { aws verifiedpermissions "$@"; }

mkdir -p .work
curl -fsSL "$RAW/policies.cedar" -o .work/policies.cedar

echo "== 1. Policy store (STRICT validation) and TinyTodo's schema"
store=$(avp create-policy-store --validation-settings mode=STRICT \
  --description "floci-labs tinytodo" --query policyStoreId --output text)
echo "$store" > .work/policy-store-id
avp put-schema --policy-store-id "$store" \
  --definition "$(jq -c '{cedarJson: tojson}' tinytodo.cedarschema.json)" >/dev/null
echo "   store $store"

add_policy() { # statement description
  avp create-policy --policy-store-id "$store" --query policyId --output text \
    --definition "$(jq -nc --arg s "$1" --arg d "$2" '{static: {statement: $s, description: $d}}')"
}

echo "== 2. One static policy per statement in TinyTodo's policies.cedar"
# shortcut: splits on ';' after dropping comment lines and folds each statement onto one
# line; breaks if a string literal holds ';' or significant whitespace (TinyTodo's don't).
n=0 # numbered like the "// Policy N" comments in policies.cedar
while IFS= read -r stmt; do
  echo "   policy $n -> $(add_policy "$stmt" "TinyTodo policy $n")"
  n=$((n + 1))
done < <(jq -Rrs 'split("\n") | map(select(test("^\\s*//") | not)) | join("\n")
  | split(";") | map(gsub("\\s+"; " ") | gsub("^ | $"; "")) | map(select(length > 0))
  | .[] + ";"' .work/policies.cedar)

fail=0
check() { # user action resourceType resourceId expected why
  local got
  got=$(avp is-authorized --policy-store-id "$store" \
    --principal "entityType=User,entityId=$1" \
    --action "actionType=Action,actionId=$2" \
    --resource "entityType=$3,entityId=$4" \
    --entities file://entities.json --query decision --output text)
  local mark="ok"; [ "$got" = "$5" ] || { mark="MISMATCH (TinyTodo said $5)"; fail=1; }
  printf '   %-7s %-11s %-22s %-6s %s  %s\n' "$1" "$2" "$3::\"$4\"" "$got" "$mark" "$6"
}

echo "== 3. The blog's session, as Verified Permissions requests"
check andrew CreateList Application TinyTodo ALLOW "policy 0: anyone may create a list"
check andrew GetList    List 0 ALLOW "policy 1: owner"
check andrew UpdateTask List 0 ALLOW "policy 1: owner toggles a task"
check aaron  GetList    List 0 ALLOW "policy 2: interns are in list-0-readers"
check aaron  UpdateTask List 0 DENY  "readers are not editors"
check kesha  GetList    List 0 DENY  "temp is not inside interns"
check emina  GetList    List 0 DENY  "no admin policy yet"

echo "== 4. STRICT mode rejects a policy that doesn't match the schema"
if out=$(add_policy 'permit (principal, action, resource is List) when { resource.ownr == principal };' "typo" 2>&1); then
  echo "   accepted $out (expected a ValidationException)"; fail=1
else
  echo "   rejected: $(echo "$out" | tail -1 | cut -c1-160)"
fi

echo "== 5. Add the blog's admin policy: no application change"
add_policy 'permit (principal in Team::"admin", action, resource in Application::"TinyTodo");' \
  "admin-omnipotence" >/dev/null
check emina GetList    List 0 ALLOW "admin team"
check emina DeleteList List 0 ALLOW "admin team"
check aaron DeleteList List 0 DENY  "interns are not admins"

[ "$fail" = 0 ] && echo "All decisions match TinyTodo." || { echo "Some decisions differ."; exit 1; }
