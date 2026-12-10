#!/usr/bin/env bash
# SERVICE : Apigee management API (import + deploy a proxy revision)
# LAYER   : Gateway — deployment
# WHY     : Proxies have their own release cycle (change a policy without touching
#           infrastructure), so they're deployed by this script, not by Terraform.
#           Each run = a NEW REVISION of the proxy; deploying with override=true swaps
#           traffic to it with no downtime. Old revisions stay for rollback.
#
#           The proxy is deployed WITH sa-apigee-runtime: that's the identity the
#           GoogleAccessToken steps use to call Gemini and Model Armor.
#
# Usage:  bash scripts/apigee-deploy-proxy.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/config/poc.env"

ORG="$PLATFORM_PROJECT_ID"
ENV_NAME="eval"
PROXY="llm-gateway"
RUNTIME_SA="sa-apigee-runtime@${PLATFORM_PROJECT_ID}.iam.gserviceaccount.com"
API="https://apigee.googleapis.com/v1/organizations/${ORG}"
TOKEN="$(gcloud auth print-access-token)"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# 1. Build the bundle: copy the proxy and generate its settings (property set) from config.
cp -r "$ROOT/apigee/proxies/$PROXY/apiproxy" "$WORK/"
mkdir -p "$WORK/apiproxy/resources/properties"
cat > "$WORK/apiproxy/resources/properties/gateway.properties" <<EOF
project=${PLATFORM_PROJECT_ID}
region=${REGION}
armor_template=llm-gateway-default
default_model=${LLM_MODEL}
EOF
(cd "$WORK" && zip -qr bundle.zip apiproxy)

# 2. Import = upload a new revision. Apigee validates the XML here.
echo ">> Importing $PROXY into org $ORG"
curl -sS -X POST "$API/apis?name=${PROXY}&action=import" \
  -H "Authorization: Bearer $TOKEN" -F "file=@$WORK/bundle.zip" > "$WORK/import.json"
REV="$(jq -r '.revision // empty' "$WORK/import.json")"
if [[ -z "$REV" ]]; then
  echo "!! Import failed:" >&2; jq . "$WORK/import.json" >&2; exit 1
fi
echo "   revision $REV"

# 3. Deploy that revision to the environment, running as the runtime service account.
echo ">> Deploying revision $REV to $ENV_NAME as $RUNTIME_SA"
curl -sS -X POST \
  "$API/environments/${ENV_NAME}/apis/${PROXY}/revisions/${REV}/deployments?override=true&serviceAccount=${RUNTIME_SA}" \
  -H "Authorization: Bearer $TOKEN" > "$WORK/deploy.json"
if jq -e '.error' "$WORK/deploy.json" >/dev/null; then
  echo "!! Deploy failed:" >&2; jq . "$WORK/deploy.json" >&2; exit 1
fi

# 4. Wait until the runtime reports READY (usually < 1 minute).
for _ in $(seq 1 30); do
  STATE="$(curl -sS "$API/environments/${ENV_NAME}/apis/${PROXY}/revisions/${REV}/deployments" \
    -H "Authorization: Bearer $TOKEN" | jq -r '.state // "UNKNOWN"')"
  echo "   state: $STATE"
  [[ "$STATE" == "READY" ]] && { echo ">> Deployed."; exit 0; }
  sleep 10
done
echo "!! Not READY after 5 minutes — check Apigee console → Proxy development → $PROXY → Deployments" >&2
exit 1
