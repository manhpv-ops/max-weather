variable "aws_region" {
  type    = string
  default = "ap-southeast-1"
}

variable "localstack_endpoint" {
  description = "LocalStack edge endpoint as reachable from this machine"
  type        = string
  default     = "http://localhost:4566"
}

variable "cloudwatch_logs_endpoint_in_cluster" {
  description = "LocalStack endpoint as reachable from pods inside kind (container IP on the kind docker network); set by scripts/deploy.sh"
  type        = string
  default     = "http://localstack:4566"
}

variable "upstream_url" {
  description = "ingress-nginx entry point as reachable from LocalStack (kind node IP + NodePort); set by scripts/deploy.sh"
  type        = string
  default     = "http://kind-node:30080"
}

variable "kubeconfig_path" {
  type    = string
  default = "~/.kube/config"
}

variable "kube_context" {
  type    = string
  default = "kind-max-weather"
}

variable "jwt_secret" {
  description = "HS256 secret for the local OAuth2 simulation (demo value by design)"
  type        = string
  sensitive   = true
  default     = "local-dev-only-secret-not-for-production"
}

variable "oauth_clients" {
  description = "Local OAuth2 clients. weather-frontend holds weather/read; reporting-service deliberately lacks it (403 demo)."
  type = map(object({
    client_secret = string
    scopes        = list(string)
  }))
  sensitive = true
  default = {
    weather-frontend = {
      client_secret = "frontend-local-secret"
      scopes        = ["weather/read"]
    }
    reporting-service = {
      client_secret = "reporting-local-secret"
      scopes        = ["weather/write"]
    }
  }
}
