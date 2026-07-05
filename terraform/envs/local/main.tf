# Local environment: kind (Kubernetes) + LocalStack Community (AWS APIs).
#
# What is real here: the Kubernetes platform (ingress-nginx, metrics-server,
# fluent-bit, the app chart with HPA), the API Gateway + Lambda resources, and
# CloudWatch Logs — all created through the same Terraform modules the AWS
# environments use.
#
# One LocalStack Community limitation is worked around explicitly: API Gateway
# *stores* custom authorizers but does not *enforce* them (Pro feature). The
# authorizer Lambda is therefore also exposed at /authz over HTTP, and
# ingress-nginx calls it via its external-auth hook — so the exact authorizer
# code that protects the API in AWS is what enforces 401/403 locally.

locals {
  project     = "max-weather"
  environment = "local"
  name_prefix = "${local.project}-${local.environment}"

  jwt_issuer   = "https://auth.${local.project}.local"
  jwt_audience = "${local.project}-api"

  tags = {
    Project     = local.project
    Environment = local.environment
    ManagedBy   = "terraform"
  }
}

module "observability" {
  source = "../../modules/observability"

  project            = local.project
  environment        = local.environment
  log_retention_days = 7
  tags               = local.tags
}

module "auth_lambdas" {
  source = "../../modules/auth-lambdas"

  name_prefix          = local.name_prefix
  jwt_secret           = var.jwt_secret
  jwt_issuer           = local.jwt_issuer
  jwt_audience         = local.jwt_audience
  required_scope       = "weather/read"
  create_token_service = true
  oauth_clients        = var.oauth_clients
  log_retention_days   = 7
  tags                 = local.tags
}

module "api_gateway" {
  source = "../../modules/api-gateway"

  name_prefix  = local.name_prefix
  stage_name   = "local"
  upstream_url = var.upstream_url

  authorizer_type               = "TOKEN"
  authorizer_invoke_arn         = module.auth_lambdas.authorizer_invoke_arn
  authorizer_function_name      = module.auth_lambdas.authorizer_function_name
  authorizer_result_ttl_seconds = 0 # no caching while testing the auth matrix

  create_token_route          = true
  token_service_invoke_arn    = module.auth_lambdas.token_service_invoke_arn
  token_service_function_name = module.auth_lambdas.token_service_function_name
  expose_authz_route          = true

  access_log_group_arn = module.observability.apigw_access_log_group_arn
  tags                 = local.tags
}

module "k8s_addons" {
  source = "../../modules/k8s-addons"

  enable_ingress_nginx = true
  ingress_nginx_values = [file("${path.module}/helm-values/ingress-nginx.yaml")]

  enable_metrics_server = true
  metrics_server_values = [file("${path.module}/helm-values/metrics-server.yaml")]

  enable_cluster_autoscaler = false # node scaling is an EKS concern; kind has fixed nodes

  enable_fluent_bit = true
  fluent_bit_values = [
    templatefile("${path.module}/helm-values/fluent-bit.yaml.tpl", {
      region         = var.aws_region
      log_group_name = module.observability.app_log_group_name
      endpoint       = var.cloudwatch_logs_endpoint_in_cluster
    })
  ]
}
