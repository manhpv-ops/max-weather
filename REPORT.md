# DevOps Technical Assessment Report (Max Weather)

Candidate: Pham Van Manh (ManhPV)
Submission: `max-weather/` (this repository)

## 1. Introduction

- Objective: A company called 'Max Weather' wants to build a platform that forecasts the weather on AWS. Required capabilities:
  - 24/7 high availability
  - OAuth2-protected APIs behind AWS API Gateway
  - Kubernetes for orchestration and traffic-based scaling
  - CI/CD with staged promotion to production
  - Application logs shipped to CloudWatch
  - Infrastructure fully in parameterized Terraform

This submission delivers the full AWS design in modular Terraform (environments `stg` and `prod`), plus a working local simulation (LocalStack Community + kind). Every dynamic result in this report (the OAuth2 401/403/200 matrix, HPA scaling, CloudWatch log delivery) was run and captured in that local environment. Evidence blocks below are raw command output.

## 2. Infrastructure Architecture

See [`docs/architecture.md`](docs/architecture.md) for the full diagrams (AWS target + local simulation) and flow description. Summary of the flow:

- Edge:
  - API Gateway (REST, regional) with an OAuth2 authorizer.
  - `COGNITO_USER_POOLS` authorizer in AWS (scope `weather/read` required).
  - Custom Lambda TOKEN authorizer as the codified alternative (assessment assumption 2). Both variants live in one `api-gateway` module, switched by a variable.
- Network:
  - VPC across 3 AZs.
  - Public subnets: NAT gateways and load balancers.
  - Private subnets: EKS nodes.
  - API Gateway reaches the cluster through a VPC Link to an internal NLB, then ingress-nginx, so no workload is internet-facing.
- Control-plane access:
  - Both stg and prod run a private-only EKS API endpoint (the Kubernetes API server is never exposed to the internet).
  - Administration and deployment go through a per-environment SSM bastion: an EC2 host in a private subnet with no public IP, no SSH and no inbound ports, reached via `aws ssm start-session`.
  - The bastion holds a cluster-admin EKS access entry and acts as the terraform/kubectl/helm runner. This is independent of the public application path.
- Compute:
  - EKS managed node groups across 3 AZs with cluster-autoscaler.
  - Prod runs an ON_DEMAND baseline (3 nodes) plus a SPOT burst group for the morning traffic peak.
- Application:
  - `weather-api` (FastAPI proxying the public Open-Meteo API), packaged as a Helm chart.
  - Deployment (non-root, read-only rootfs, probes, zero-downtime rolling update), Service, Ingress, HPA (CPU 60%), PodDisruptionBudget, zone+host topology spread.
- Observability:
  - fluent-bit DaemonSet ships structured JSON pod logs to a Terraform-managed CloudWatch log group with retention.
  - API Gateway access logs and a 5xx CloudWatch alarm are also codified.

## 3. Code Explanation

Repository layout:

```
terraform/modules/       reusable building blocks
  network/               VPC wrapper (3 AZ, NAT strategy is a variable)
  eks/                   EKS + managed node groups, IRSA enabled, control-plane logs
  k8s-addons/            ingress-nginx, metrics-server, cluster-autoscaler, fluent-bit
  auth-cognito/          user pool + hosted domain + resource server (weather/read|write)
                         + client_credentials app clients (incl. a no-scope client
                         used to prove the 403 case)
  auth-lambdas/          token-service + JWT authorizer Lambdas (local OAuth2 simulation)
  api-gateway/           REST {proxy+} HTTP_PROXY, switchable authorizer, VPC Link,
                         access logging, stage deployment triggers
  observability/         log groups with retention + API 5xx alarm
  ecr/                   immutable-tag repositories with lifecycle policy
  bastion/               SSM-managed ops host (private subnet, egress-only) for
                         reaching the private EKS API endpoint
terraform/stacks/platform/   the full AWS composition (network->eks->addons->cognito->apigw)
terraform/envs/          thin instantiations: bootstrap, local, stg, prod
kubernetes/weather-api/  Helm chart + values-{local,stg,prod}.yaml
jenkins/                 Jenkinsfile.build (immutable tags, smoke test, ECR)
                         Jenkinsfile.deploy (stg -> verify -> manual gate -> prod, --atomic)
postman/                 collection (6 requests, 8 assertions) + local environment
scripts/, deploy/, Makefile   one-command local simulation (up/deploy/test/load-test)
```

Design decisions:

- stg and prod differ only in variables (node shapes, NAT per AZ, retention, HPA bounds). Both instantiate the same `stacks/platform` composition, so staging rehearses production instead of drifting from it.
- Parameterization (req. 7): no hardcoded account IDs, profiles, buckets or regions. S3 backend uses `-backend-config`. Cloud-specific choices are isolated in module seams. Everything above the load balancer is plain Kubernetes, so the local environment runs the identical Helm chart and add-on modules on kind. That is the portability proof.
- State bootstrap (`envs/bootstrap`): documents its own chicken-and-egg (local state first, then optional migrate) and uses provider-v5-correct split S3 resources.

## 4. Component Explanation

Local simulation and known LocalStack limits.

LocalStack Community cannot run three things this design needs: EKS, Cognito, and enforcement of API Gateway authorizers (all Pro features, checked before building). The simulation covers these without changing the architecture:

| AWS component | Local stand-in | Fidelity |
|---|---|---|
| EKS | kind, 3 nodes | same Helm chart + same `k8s-addons` Terraform module |
| Cognito token endpoint | `token-service` Lambda behind `POST /oauth/token` | same client_credentials contract, HS256 instead of RS256 |
| API GW authorizer enforcement | ingress-nginx `auth-url` -> the same authorizer Lambda via its `/authz` HTTP route | the exact code API Gateway would invoke makes the allow/deny decision on every request |
| CloudWatch Logs | LocalStack CloudWatch Logs | same fluent-bit pipeline (Go `cloudwatch` output locally as it accepts an HTTP endpoint URL; C `cloudwatch_logs` on EKS) |

Components at a glance:

- EKS self-components (`k8s-addons` module):
  - ingress-nginx: expose the application through an internal NLB.
  - cluster-autoscaler: scale node count up/down based on cluster resource utilization.
  - metrics-server: feed CPU metrics to the HPA.
  - fluent-bit: stream container logs to CloudWatch.
- AWS Cognito (oauth2 authentication):
  - User pool.
  - App client: application identity (client_credentials, with a no-scope client to prove the 403 case).
  - Resource server: define scopes for the app (`weather/read`, `weather/write`).
- AWS API Gateway:
  - Authorizer: Cognito user-pool authorizer (or the Lambda TOKEN authorizer, by variable).
  - Resource: `{proxy+}` with the authorizer set as the authorization method, VPC Link to the internal NLB.
- Application deployment (packaged via Helm):
  - Deployment: application manifest on EKS (non-root, read-only rootfs, liveness/readiness probes).
  - Service: expose the application port.
  - Ingress: route traffic from the ingress controller to the service.
  - HPA: scale pods up/down on CPU utilization (60% target).

## 5. Testing

### a. OAuth2 API authorization (deliverable 6)

`scripts/test.sh` runs the full matrix through the whole chain (API Gateway, ingress, authorizer, then the app):

```
== OAuth2 authorization matrix ==
  PASS  no token -> 401 (got 401)
  PASS  garbage token -> 401 (got 401)
  PASS  token issued (client_credentials)
  PASS  tampered signature -> 401 (got 401)
  PASS  valid token -> 200 (got 200)
  PASS  forecast payload returned
  PASS  token without weather/read scope -> 403 (got 403)
  PASS  bad client secret -> 401 from token endpoint (got 401)
```

Same collection run headlessly in Postman (`npx newman run ...`):

```
→ 02 - Forecast with valid token (200)   [200 OK]  ✓ authorized request succeeds ✓ forecast payload present
→ 03 - Forecast without token (401)      [401]     ✓ unauthenticated request rejected
→ 04 - Forecast with tampered token      [401]     ✓ invalid signature rejected
→ 05 - Get token (client w/o read scope) [200 OK]  ✓ token issued
→ 06 - Forecast with disallowed scope    [403]     ✓ missing weather/read scope rejected
assertions: 8 executed, 0 failed
```

Postman authorization config (same as the AWS Cognito setup):

- Grant type: Client Credentials
- Client ID / Secret: Cognito app client ID/secret (local: token-service client)
- Scope: `weather/read`
- Access token URL: POST to the token endpoint

This covers the three required cases: valid token (200), no token (401), and scope not allowed (403), plus tampered-token and bad-secret negatives.

### b. CloudWatch Logs (deliverable 2, "CloudWatch services tested")

```
== CloudWatch Logs (fluent-bit -> LocalStack) ==
  PASS  7 log stream(s) in /max-weather/local/application
  PASS  application request logs found in CloudWatch
```

The log group is created by Terraform (`observability` module) with retention; fluent-bit only appends. One stream per pod, each event enriched with Kubernetes metadata (namespace, pod, container image, node):

```
$ aws logs describe-log-streams --log-group-name /max-weather/local/application ...
pod-kube.var.log.containers.weather-api-6fc5f697f8-8qzrr_weather_weather-api-....log
pod-kube.var.log.containers.ingress-nginx-controller-7f5d8fd64d-sx88v_....log
...
$ aws logs get-log-events ... | jq
{"kubernetes":{"namespace_name":"weather","pod_name":"weather-api-6fc5f697f8-8qzrr",
 "container_image":"docker.io/library/weather-api:dev","host":"max-weather-worker",...},
 "log":"INFO:     10.244.2.1:58098 - \"GET /healthz HTTP/1.1\" 200 OK", ...}
```

Application request logs are structured JSON (one object per line), so CloudWatch Logs Insights can query fields (`status`, `duration_ms`, `client_id`) directly.

### c. Scaling (deliverable 2, "scaling code tested")

Scenario: keep the HPA at its production threshold (60% CPU, not lowered for the demo) and generate real load instead. `scripts/load-test.sh` runs 24 parallel authenticated clients against a CPU-weighted endpoint for 180s.

```
== before ==
NAME          REFERENCE                TARGETS       MINPODS  MAXPODS  REPLICAS
weather-api   Deployment/weather-api   cpu: 2%/60%   2        6        2

== generating load: 24 parallel clients for 180s against /v1/burn ==
weather-api   Deployment/weather-api   cpu: 7%/60%     2   6   2
weather-api   Deployment/weather-api   cpu: 172%/60%   2   6   2
weather-api   Deployment/weather-api   cpu: 207%/60%   2   6   4     <- scale-out
weather-api   Deployment/weather-api   cpu: 216%/60%   2   6   6     <- max replicas
weather-api   Deployment/weather-api   cpu: 257%/60%   2   6   6
...
== after load ==
weather-api   Deployment/weather-api   cpu: 245%/60%   2   6   6
pod/weather-api-6fc5f697f8-8qzrr   1/1  Running  2m42s   (4 new pods)
pod/weather-api-6fc5f697f8-w76rf   1/1  Running  8m43s   (2 original pods)
(scale-down happens after the 300s stabilization window)
```

metrics-server at steady state:

```
NAME          REFERENCE                TARGETS       MINPODS   MAXPODS   REPLICAS
weather-api   Deployment/weather-api   cpu: 2%/60%   2         6         2
```

Node-level scaling (cluster-autoscaler) is codified for EKS with IRSA and auto-discovery tags. It cannot be demonstrated on kind (fixed node count), so it is called out here rather than claimed as tested.

### d. High availability

- 2 replicas minimum (3 in prod, one per AZ), PDB `minAvailable`, zone/host topology spread, `maxUnavailable: 0` rolling update, preStop drain hook, liveness + readiness probes, non-root read-only containers.
- ingress-nginx itself runs >=2 replicas with its own HPA in the AWS values.
- Observed during the load test: replicas spread across both worker nodes by the topology spread constraints.

```
weather-api-...-8qzrr   max-weather-worker
weather-api-...-wvnl8   max-weather-worker
weather-api-...-b6s74   max-weather-worker2
weather-api-...-d2bdw   max-weather-worker2
weather-api-...-gg2t8   max-weather-worker2
weather-api-...-w76rf   max-weather-worker2
```

## 6. CI/CD (requirement 5)

- `jenkins/Jenkinsfile.build`: checkout -> skip-if-published (immutable git-SHA tags) -> build -> container smoke test (`/healthz`) -> push to ECR with `get-login-password`.
- `jenkins/Jenkinsfile.deploy`: helm lint -> deploy to staging (`--wait --atomic`, auto-rollback) -> verify staging on the real authenticated path (401 without token, 200 with token, via API Gateway) -> manual approval gate -> identical deploy to production -> production verification.
- The local `scripts/deploy.sh` runs the same helm command as the deploy stage, so the pipeline logic is exercised on every local run.
- Because the EKS API server is private in stg and prod, the Jenkins deploy agent must run inside the VPC (an in-VPC/in-cluster agent or the bastion itself) so `helm`/`kubectl` can reach the control plane; the build agent has no such requirement.

## 7. How to Run

```bash
make up && make deploy && make test      # full local simulation
make load-test                           # HPA scale-out demo
make validate                            # terraform fmt/validate all envs + helm lint
```

AWS: `envs/bootstrap` (state + ECR) first. Then, because stg and prod run a private-only EKS API endpoint, each environment is applied in two phases (detailed in the README):

- Phase A (admin workstation): create the network and the SSM bastion only, with `terraform apply -target=module.platform.module.network -target=module.platform.module.bastion`.
- Phase B (from the bastion, via `aws ssm start-session`): full `terraform init -backend-config=backend.hcl && terraform apply` from inside the VPC, where the private API server is reachable.

Outputs include the API invoke URL, Cognito token endpoint, client IDs and the bastion instance ID for the same Postman collection.

## 8. Deliverables Checklist

| # | Deliverable | Where |
|---|---|---|
| 1 | Architecture diagram | `docs/architecture.md` (AWS + local, mermaid) |
| 2 | Modularised Terraform, CloudWatch + scaling tested | `terraform/` (9 modules, 1 stack, 4 envs); evidence 5b, 5c |
| 3 | K8s artifacts: Deployment, Service, ingress controller, Ingress | `kubernetes/weather-api/` chart; controller via `k8s-addons` module |
| 4 | Jenkins pipeline to deploy to Kubernetes | `jenkins/Jenkinsfile.deploy` (+ build pipeline) |
| 5 | API deployed to AWS API Gateway | `api-gateway` module (proxy, authorizer, VPC Link, access logs), applied and tested against LocalStack |
| 6 | Working Postman script with authentication | `postman/`, 8/8 assertions pass via newman (5a) |
