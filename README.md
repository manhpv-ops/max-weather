# Max Weather - DevOps Technical Assessment

Production-ready, highly available weather-forecast platform on AWS +
Kubernetes, with a fully working local simulation (LocalStack + kind) used to
run and capture every test result in the report.

- Architecture & diagrams: [`docs/architecture.md`](docs/architecture.md)
- Assessment report with test evidence: [`REPORT.md`](REPORT.md)

## Layout

```
app/                        FastAPI weather service (proxies Open-Meteo, /healthz, /readyz)
kubernetes/weather-api/     Helm chart: Deployment, Service, Ingress, HPA, PDB
terraform/
  modules/                  network, eks, ecr, k8s-addons, auth-cognito,
                            auth-lambdas, api-gateway, observability, bastion
  stacks/platform/          full AWS composition (instantiated by stg + prod)
  envs/
    bootstrap/              TF state bucket + lock table + shared ECR
    local/                  LocalStack + kind simulation (applied & tested here)
    stg/, prod/             AWS environments (thin stack instantiations)
jenkins/                    Jenkinsfile.build, Jenkinsfile.deploy (stg -> approval -> prod)
postman/                    collection + local environment (OAuth2 client_credentials)
scripts/                    up / deploy / test / load-test / down
deploy/                     kind cluster config, LocalStack docker-compose
```

## Quick start (local simulation)

Prereqs: docker, kind, kubectl, helm, terraform, aws CLI, jq, curl.

```bash
make up          # LocalStack (community v4) + 3-node kind cluster
make deploy      # build image -> terraform apply envs/local -> helm deploy app
make test        # OAuth2 401/403/200 matrix, CloudWatch logs, HPA metrics
make load-test   # sustained load; watch the HPA scale 2 -> 6
make down        # tear down
make validate    # terraform fmt/validate all envs + helm lint (no cloud needed)
```

`make deploy` prints the API base URL and token URL; put the printed API ID
into `postman/MaxWeather.local.postman_environment.json` to run the Postman
collection.

## Deploying to AWS

Both `stg` and `prod` run a private-only EKS API endpoint: the Kubernetes
control plane is never exposed to the internet. All `terraform apply` and
`kubectl`/`helm` traffic goes through a per-environment bastion (an
SSM-managed EC2 host in a private subnet with no public IP, no SSH and no
inbound ports). This does not affect the public application, which is served
through API Gateway, the VPC Link and the internal NLB regardless.

Because the API server is private, the environment is applied in two phases:

1. Bootstrap (from anywhere, these are global AWS APIs):
   `terraform -chdir=terraform/envs/bootstrap apply` (state bucket, lock
   table, ECR). See the two-phase note in that file.
2. Phase A, network + bastion (from an admin workstation, once per env).
   Copy `envs/stg/backend.hcl.example` to `backend.hcl`, fill in the bucket,
   `terraform init -backend-config=backend.hcl`, then create just the VPC and
   the bastion (no EKS yet, so no private-endpoint dependency):

   ```bash
   terraform apply -target=module.platform.module.network \
                   -target=module.platform.module.bastion
   ```

3. Phase B, everything else, from the bastion. Connect over SSM and run
   the full apply from inside the VPC, where the private API server is
   reachable:

   ```bash
   aws ssm start-session --target "$(terraform output -raw bastion_instance_id)"
   # on the bastion: git clone the repo, then
   terraform -chdir=terraform/envs/stg init -backend-config=backend.hcl
   terraform -chdir=terraform/envs/stg apply
   ```

   Phase B creates EKS, add-ons, Cognito, API Gateway (Cognito authorizer,
   VPC Link to the internal NLB) and CloudWatch groups/alarms. The bastion is
   already granted cluster-admin via an EKS access entry, so `kubectl`/`helm`
   work immediately.
4. Point the Jenkins pipelines at the repo: `Jenkinsfile.build` publishes
   immutable image tags to ECR; `Jenkinsfile.deploy` releases to staging,
   verifies the authenticated request path, then gates production behind a
   manual approval (requirement 5). Because the API server is private, the
   Jenkins deploy agent must run inside the VPC (an in-VPC/EKS agent or
   the bastion itself) so `helm`/`kubectl` can reach it; the build agent has
   no such requirement.
5. Same Postman collection, with the Cognito token endpoint and API Gateway
   invoke URL from `terraform output`.

## OAuth2 model

| | Local (LocalStack Community) | AWS (stg/prod) |
|---|---|---|
| Token endpoint | `POST /oauth/token` Lambda (HS256, client_credentials) | Cognito `/oauth2/token` |
| Authorizer | Custom Lambda authorizer (assessment assumption 2) | `COGNITO_USER_POOLS` with `weather/read` scope |
| Local enforcement | ingress-nginx `auth-url` -> the same authorizer Lambda | API Gateway enforces natively |

LocalStack Community stores but does not enforce API Gateway authorizers
(Pro feature); the ingress external-auth hook keeps enforcement observable
locally using the identical authorizer code. Details in
[`docs/architecture.md`](docs/architecture.md).
