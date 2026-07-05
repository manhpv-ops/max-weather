#!/usr/bin/env bash
# HPA demonstration: sustained CPU-heavy load through the authenticated
# ingress, watching the HPA scale replicas up.
#   usage: scripts/load-test.sh [duration_seconds] [parallelism]
set -uo pipefail
cd "$(dirname "$0")/.."

DURATION=${1:-180}
PARALLEL=${2:-20}
KUBE_CONTEXT=kind-max-weather

API_ID=$(terraform -chdir=terraform/envs/local output -raw rest_api_id)
TOKEN_URL="http://localhost:4566/restapis/$API_ID/local/_user_request_/oauth/token"
INGRESS="http://localhost:8080" # kind hostPort -> ingress-nginx NodePort

TOKEN=$(curl -s -X POST "$TOKEN_URL" -H "Content-Type: application/x-www-form-urlencoded" \
    -d "grant_type=client_credentials&client_id=weather-frontend&client_secret=frontend-local-secret" | jq -r .access_token)

echo "== before =="
kubectl --context $KUBE_CONTEXT -n weather get hpa,pods -l app.kubernetes.io/name=weather-api

echo "== generating load: $PARALLEL parallel clients for ${DURATION}s against /v1/burn =="
END=$((SECONDS + DURATION))
for i in $(seq 1 "$PARALLEL"); do
    (
        while [ $SECONDS -lt $END ]; do
            curl -s -o /dev/null -H "Authorization: Bearer $TOKEN" "$INGRESS/v1/burn?ms=200"
        done
    ) &
done

# Watch scaling while the load runs.
while [ $SECONDS -lt $END ]; do
    sleep 15
    kubectl --context $KUBE_CONTEXT -n weather get hpa weather-api --no-headers
done
wait

echo "== after load =="
kubectl --context $KUBE_CONTEXT -n weather get hpa,pods -l app.kubernetes.io/name=weather-api
echo "(scale-down happens after the 300s stabilization window)"
