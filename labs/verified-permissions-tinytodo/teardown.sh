#!/usr/bin/env bash
# Destroys everything run.sh's Terraform created.
set -euo pipefail
cd "$(dirname "$0")"
export AWS_ENDPOINT_URL="${AWS_ENDPOINT_URL:-http://localhost:4566}"
TF="${TF:-terraform}"
[ -f infra/terraform.tfstate ] || { echo "nothing to tear down"; exit 0; }
"$TF" -chdir=infra destroy -auto-approve -input=false -var "endpoint=$AWS_ENDPOINT_URL" >/dev/null
rm -f infra/token-entities.json
echo "destroyed"
