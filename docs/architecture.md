# Max Weather - Infrastructure Architecture

## AWS target architecture (stg / prod)

```mermaid
flowchart TB
    subgraph clients["Clients"]
        FE["Frontend apps / Postman"]
        OPS["Operators / Jenkins deploy agent"]
    end

    subgraph aws["AWS (per environment: stg, prod)"]
        subgraph edge["API edge"]
            APIGW["API Gateway (REST, regional)<br/>{proxy+} HTTP_PROXY"]
            COG["Cognito User Pool<br/>OAuth2 client_credentials<br/>resource server: weather/read, weather/write"]
            AUTHZ["Authorizer<br/>COGNITO_USER_POOLS<br/>(custom Lambda authorizer<br/>codified as the alternative)"]
        end

        subgraph vpc["VPC - 3 AZs"]
            VPCLINK["VPC Link"]
            subgraph public["Public subnets"]
                NAT["NAT Gateway(s)<br/>1 shared (stg) / per-AZ (prod)"]
            end
            subgraph private["Private subnets"]
                NLB["Internal NLB"]
                BASTION["SSM bastion<br/>no public IP, no SSH<br/>terraform / kubectl / helm"]
                subgraph eks["EKS cluster - private-only API endpoint"]
                    NGINX["ingress-nginx<br/>(2+ replicas, HPA)"]
                    APP["weather-api pods<br/>Deployment + HPA (CPU 60%)<br/>PDB, topology spread"]
                    FB["fluent-bit DaemonSet"]
                    CA["cluster-autoscaler"]
                    MS["metrics-server"]
                end
            end
        end

        ECR["ECR<br/>max-weather/weather-api"]
        CW["CloudWatch Logs + Alarms<br/>/max-weather/&lt;env&gt;/application<br/>apigw access logs, 5xx alarm"]
        OM["Open-Meteo public API"]
    end

    FE -- "1. POST /oauth2/token" --> COG
    FE -- "2. Bearer JWT" --> APIGW
    APIGW --- AUTHZ
    AUTHZ -. "validate JWT + scope" .-> COG
    APIGW -- "3. proxy via" --> VPCLINK --> NLB --> NGINX --> APP
    APP -- "forecast data (via NAT)" --> OM
    FB -- "pod logs" --> CW
    APIGW -- "access logs" --> CW
    MS -. "CPU metrics" .-> APP
    CA -. "scale node groups" .-> eks
    eks -. "pull images" .-> ECR
    OPS -. "aws ssm start-session" .-> BASTION
    BASTION -- "EKS API :443<br/>(cluster-admin access entry)" --> eks
```

### Request flow

1. A client obtains an access token from the Cognito token endpoint using the
   OAuth2 `client_credentials` grant (client id + secret exchanged for a JWT
   with `weather/read` scope).
2. The client calls the API Gateway stage URL with `Authorization: Bearer`.
   The authorizer rejects missing/invalid tokens (401) and tokens lacking the
   `weather/read` scope (403).
3. Authorized requests are proxied through a VPC Link to the internal NLB
   fronting ingress-nginx, which routes to the `weather-api` Service and pods.

### Availability & scaling

| Layer | Mechanism |
|---|---|
| Pods | HPA 2-6 (stg) / 3-12 (prod) at 60% CPU; PDB `minAvailable`; zone + host topology spread; rolling updates `maxUnavailable: 0`; liveness/readiness probes |
| Nodes | EKS managed node groups across 3 AZs; cluster-autoscaler (prod adds a SPOT burst group for the morning peak) |
| Network | 3 AZs; prod uses one NAT gateway per AZ; internal NLB is cross-zone |
| Edge | API Gateway is a managed, multi-AZ service |

### Control-plane access

In both stg and prod the EKS API server endpoint is private (no public
access). All administration and deployment run from a per-environment SSM
bastion: an EC2 host in a private subnet with no public IP, no SSH and no
inbound ports, reached with `aws ssm start-session`. It holds a cluster-admin
EKS access entry and acts as the terraform/kubectl/helm runner. The
environment is therefore applied in two phases: network + bastion first (from
an admin workstation), then the full stack from the bastion. This is
independent of the public application path (API Gateway, VPC Link, NLB).

### Observability

fluent-bit ships structured JSON pod logs to a Terraform-managed CloudWatch
log group (with retention); API Gateway access logs go to a second group; a
CloudWatch alarm fires on elevated 5xx.

### Portability (requirement 7)

All names, regions, CIDRs, node shapes and domain prefixes are variables;
environments are thin instantiations of one `stacks/platform` composition
built from cloud-agnostic seams (`network`, `eks`, `k8s-addons`, ...).
Everything above the load balancer (Helm chart, ingress, HPA, fluent-bit) is
plain Kubernetes and moves to any conformant cluster unchanged. The local
environment proves this by running the same modules against kind.

## Local simulation (LocalStack + kind)

```mermaid
flowchart TB
    subgraph host["Developer machine"]
        PM["Postman / curl"]
        subgraph ls["LocalStack (community v4)"]
            LAPI["API Gateway (REST)<br/>{proxy+} + /oauth/token + /authz"]
            LTOK["Lambda: token-service<br/>(HS256 client_credentials issuer)"]
            LAUTH["Lambda: authorizer<br/>policy contract + HTTP contract"]
            LCW["CloudWatch Logs"]
        end
        subgraph kind["kind cluster (3 nodes)"]
            KNGINX["ingress-nginx (NodePort 30080)"]
            KAPP["weather-api pods + HPA"]
            KFB["fluent-bit"]
            KMS["metrics-server"]
        end
    end

    PM -- "POST /oauth/token" --> LAPI --> LTOK
    PM -- "Bearer JWT" --> LAPI -- "HTTP_PROXY" --> KNGINX
    KNGINX -- "auth-url subrequest /authz" --> LAUTH
    KNGINX --> KAPP
    KFB -- "pod logs" --> LCW
    KMS -. "CPU metrics" .-> KAPP
```

### Fidelity note

LocalStack Community stores API Gateway custom authorizers but does not
enforce them (Pro feature). To keep enforcement observable locally, the
authorizer Lambda also answers an HTTP contract at `/authz`, and
ingress-nginx's external-auth hook (`nginx.ingress.kubernetes.io/auth-url`)
consults it on every request. As a result, the 401/403/200 matrix
demonstrated locally is produced by the same deployed authorizer code that
API Gateway invokes in AWS. Cognito and EKS are likewise Pro/absent in
LocalStack Community, hence the HS256 token-service Lambda (mirroring
Cognito's token endpoint contract) and kind (mirroring EKS; every add-on is
installed by the same Terraform module used for EKS).
