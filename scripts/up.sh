#!/usr/bin/env bash
# Bring up the local simulation substrate: LocalStack (AWS APIs) + kind (K8s).
set -euo pipefail
cd "$(dirname "$0")/.."

echo "==> Starting LocalStack (community v4)"
docker network inspect kind >/dev/null 2>&1 || docker network create kind
docker compose -f deploy/localstack/docker-compose.yml up -d

echo "==> Creating kind cluster (1 control-plane + 2 workers)"
if ! kind get clusters 2>/dev/null | grep -qx max-weather; then
    kind create cluster --config deploy/kind/cluster.yaml --wait 120s
else
    echo "    cluster already exists"
fi

echo "==> Waiting for LocalStack to be healthy"
for i in $(seq 1 60); do
    if curl -fsS http://localhost:4566/_localstack/health >/dev/null 2>&1; then break; fi
    sleep 2
done
curl -fsS http://localhost:4566/_localstack/info | jq -r '"    LocalStack \(.version) (\(.edition))"'

kubectl --context kind-max-weather get nodes
echo "==> Ready. Next: scripts/deploy.sh"
