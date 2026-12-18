#!/usr/bin/env bash
# Deletes the policy store run.sh created.
set -euo pipefail
cd "$(dirname "$0")"
export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}"
export AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}"
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
export AWS_ENDPOINT_URL="${AWS_ENDPOINT_URL:-http://localhost:4566}"
[ -f .work/policy-store-id ] || { echo "nothing to tear down"; exit 0; }
aws verifiedpermissions delete-policy-store --policy-store-id "$(cat .work/policy-store-id)"
rm -rf .work
echo "deleted"
