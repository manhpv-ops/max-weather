#!/usr/bin/env bash
# Deploy everything to the local simulation:
#   1. build the weather-api image and load it into kind
#   2. terraform apply the local env (LocalStack: API GW, Lambdas, CloudWatch
#      log groups; kind: ingress-nginx, metrics-server, fluent-bit)
#   3. helm-deploy the app chart (the same command Jenkinsfile.deploy runs)
set -euo pipefail
cd "$(dirname "$0")/.."

KUBE_CONTEXT=kind-max-weather
IMAGE=weather-api:dev

echo "==> Building application image"
docker build -q -t "$IMAGE" app/
kind load docker-image "$IMAGE" --name max-weather

echo "==> Discovering container network addresses"
# LocalStack as seen from inside kind pods (fluent-bit, ingress auth-url).
LS_IP=$(docker inspect localstack -f '{{.NetworkSettings.Networks.kind.IPAddress}}')
# kind node as seen from inside the LocalStack container (API GW upstream).
NODE_IP=$(docker inspect max-weather-control-plane -f '{{.NetworkSettings.Networks.kind.IPAddress}}')
echo "    LocalStack in-cluster: http://$LS_IP:4566"
echo "    Ingress upstream for API GW: http://$NODE_IP:30080"

echo "==> Terraform apply (envs/local)"
terraform -chdir=terraform/envs/local init -upgrade -input=false >/dev/null
terraform -chdir=terraform/envs/local apply -auto-approve -input=false \
    -var "upstream_url=http://$NODE_IP:30080" \
    -var "cloudwatch_logs_endpoint_in_cluster=http://$LS_IP:4566"

API_ID=$(terraform -chdir=terraform/envs/local output -raw rest_api_id)
AUTHZ_PATH=$(terraform -chdir=terraform/envs/local output -raw authz_path)
AUTH_URL="http://$LS_IP:4566$AUTHZ_PATH"
echo "    REST API: $API_ID"
echo "    ingress auth-url: $AUTH_URL"

echo "==> Deploying weather-api chart (same command the Jenkins deploy stage runs)"
helm upgrade --install weather-api kubernetes/weather-api \
    --kube-context "$KUBE_CONTEXT" \
    --namespace weather --create-namespace \
    -f kubernetes/weather-api/values.yaml \
    -f kubernetes/weather-api/values-local.yaml \
    --set-string "ingress.annotations.nginx\.ingress\.kubernetes\.io/auth-url=$AUTH_URL" \
    --set image.repository=weather-api \
    --set image.tag=dev \
    --wait --timeout 5m

echo "==> Waiting for rollouts"
kubectl --context "$KUBE_CONTEXT" -n ingress-nginx rollout status deploy/ingress-nginx-controller --timeout 180s
kubectl --context "$KUBE_CONTEXT" -n weather rollout status deploy/weather-api --timeout 180s

echo
echo "==> Endpoints"
echo "    API (via LocalStack API GW): http://localhost:4566/restapis/$API_ID/local/_user_request_"
echo "    Token URL:                   http://localhost:4566/restapis/$API_ID/local/_user_request_/oauth/token"
echo "    Ingress direct (host):       http://localhost:8080"
echo
sed -i "s|restapis/[a-z0-9]*/local|restapis/$API_ID/local|g; s|REPLACE_API_ID|$API_ID|g" \
    postman/MaxWeather.local.postman_environment.json
echo "Postman environment updated with API ID $API_ID"
echo "Next: scripts/test.sh"
