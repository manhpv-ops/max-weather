#!/usr/bin/env bash
# Tear down the local simulation.
set -uo pipefail
cd "$(dirname "$0")/.."

kind delete cluster --name max-weather 2>/dev/null || true
docker compose -f deploy/localstack/docker-compose.yml down -v 2>/dev/null || true
rm -rf terraform/envs/local/terraform.tfstate* terraform/envs/local/.terraform
echo "done"
