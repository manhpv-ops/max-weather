#!/usr/bin/env bash
# End-to-end verification of the local simulation:
#   - OAuth2 matrix through API GW -> ingress-nginx -> authorizer Lambda -> app
#   - CloudWatch Logs receiving application logs via fluent-bit
#   - HPA wired to metrics-server
set -uo pipefail
cd "$(dirname "$0")/.."

export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_DEFAULT_REGION=ap-southeast-1
EP="--endpoint-url=http://localhost:4566"
KUBE_CONTEXT=kind-max-weather

API_ID=$(terraform -chdir=terraform/envs/local output -raw rest_api_id)
LOG_GROUP=$(terraform -chdir=terraform/envs/local output -raw app_log_group_name)
BASE="http://localhost:4566/restapis/$API_ID/local/_user_request_"
TOKEN_URL="$BASE/oauth/token"

PASS=0; FAIL=0
check() { # check <name> <expected> <actual>
    if [ "$2" = "$3" ]; then PASS=$((PASS+1)); echo "  PASS  $1 (got $3)";
    else FAIL=$((FAIL+1)); echo "  FAIL  $1 (expected $2, got $3)"; fi
}

echo "== OAuth2 authorization matrix =="

CODE=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/v1/forecast?city=Singapore")
check "no token -> 401" 401 "$CODE"

CODE=$(curl -s -o /dev/null -w '%{http_code}' -H "Authorization: Bearer not.a.jwt" "$BASE/v1/forecast?city=Singapore")
check "garbage token -> 401" 401 "$CODE"

TOKEN=$(curl -s -X POST "$TOKEN_URL" -H "Content-Type: application/x-www-form-urlencoded" \
    -d "grant_type=client_credentials&client_id=weather-frontend&client_secret=frontend-local-secret" | jq -r .access_token)
[ -n "$TOKEN" ] && [ "$TOKEN" != "null" ] && { PASS=$((PASS+1)); echo "  PASS  token issued (client_credentials)"; } || { FAIL=$((FAIL+1)); echo "  FAIL  token issuance"; }

CODE=$(curl -s -o /dev/null -w '%{http_code}' -H "Authorization: Bearer ${TOKEN}x" "$BASE/v1/forecast?city=Singapore")
check "tampered signature -> 401" 401 "$CODE"

CODE=$(curl -s -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $TOKEN" "$BASE/v1/forecast?city=Singapore")
check "valid token -> 200" 200 "$CODE"

BODY=$(curl -s -H "Authorization: Bearer $TOKEN" "$BASE/v1/forecast?city=Singapore")
echo "$BODY" | jq -e '.forecast' >/dev/null && { PASS=$((PASS+1)); echo "  PASS  forecast payload returned"; } || { FAIL=$((FAIL+1)); echo "  FAIL  forecast payload"; }

NOSCOPE=$(curl -s -X POST "$TOKEN_URL" -H "Content-Type: application/x-www-form-urlencoded" \
    -d "grant_type=client_credentials&client_id=reporting-service&client_secret=reporting-local-secret" | jq -r .access_token)
CODE=$(curl -s -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $NOSCOPE" "$BASE/v1/forecast?city=Singapore")
check "token without weather/read scope -> 403" 403 "$CODE"

CODE=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$TOKEN_URL" -H "Content-Type: application/x-www-form-urlencoded" \
    -d "grant_type=client_credentials&client_id=weather-frontend&client_secret=WRONG")
check "bad client secret -> 401 from token endpoint" 401 "$CODE"

echo
echo "== CloudWatch Logs (fluent-bit -> LocalStack) =="
STREAMS=$(aws $EP logs describe-log-streams --log-group-name "$LOG_GROUP" --query 'length(logStreams)' --output text 2>/dev/null || echo 0)
[ "${STREAMS:-0}" -gt 0 ] && { PASS=$((PASS+1)); echo "  PASS  $STREAMS log stream(s) in $LOG_GROUP"; } || { FAIL=$((FAIL+1)); echo "  FAIL  no log streams in $LOG_GROUP"; }

EVENTS=$(aws $EP logs filter-log-events --log-group-name "$LOG_GROUP" --filter-pattern forecast --max-items 3 --query 'length(events)' --output text 2>/dev/null | head -1)
[ "${EVENTS:-0}" -gt 0 ] && { PASS=$((PASS+1)); echo "  PASS  application request logs found in CloudWatch"; } || { FAIL=$((FAIL+1)); echo "  FAIL  no application logs matched"; }

echo
echo "== HPA / metrics-server =="
kubectl --context $KUBE_CONTEXT -n weather get hpa weather-api
CURRENT=$(kubectl --context $KUBE_CONTEXT -n weather get hpa weather-api -o jsonpath='{.status.currentMetrics[0].resource.current.averageUtilization}' 2>/dev/null)
[ -n "${CURRENT:-}" ] && { PASS=$((PASS+1)); echo "  PASS  HPA reads live CPU metrics (${CURRENT}%)"; } || { FAIL=$((FAIL+1)); echo "  FAIL  HPA has no metrics"; }

echo
echo "================================"
echo "  $PASS passed, $FAIL failed"
echo "================================"
exit $([ $FAIL -eq 0 ] && echo 0 || echo 1)
