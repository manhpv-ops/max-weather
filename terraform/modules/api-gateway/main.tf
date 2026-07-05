# REST API in front of the Kubernetes-hosted weather API.
#
#   {proxy+} ANY  --HTTP_PROXY-->  upstream (ingress-nginx: NLB in AWS via VPC
#                                  Link, kind NodePort locally)
#   /oauth/token POST --AWS_PROXY--> token service Lambda   (local simulation)
#   /authz       ANY  --AWS_PROXY--> authorizer Lambda      (local simulation;
#                                  ingress-nginx auth-url backend)
#
# Authorization on the proxy methods is switchable:
#   authorizer_type = "TOKEN"               custom Lambda authorizer (local)
#   authorizer_type = "COGNITO_USER_POOLS"  Cognito OAuth2 (stg/prod)

locals {
  use_cognito = var.authorizer_type == "COGNITO_USER_POOLS"
}

resource "aws_api_gateway_rest_api" "this" {
  name        = "${var.name_prefix}-api"
  description = "Max Weather public API (proxy to EKS via ingress-nginx)"

  endpoint_configuration {
    types = ["REGIONAL"]
  }

  tags = var.tags
}

# ---------------------------------------------------------------------------
# Authorizer
# ---------------------------------------------------------------------------

resource "aws_api_gateway_authorizer" "this" {
  name                             = "${var.name_prefix}-oauth2"
  rest_api_id                      = aws_api_gateway_rest_api.this.id
  type                             = var.authorizer_type
  identity_source                  = "method.request.header.Authorization"
  authorizer_result_ttl_in_seconds = var.authorizer_result_ttl_seconds

  # Lambda (TOKEN) authorizer
  authorizer_uri = local.use_cognito ? null : var.authorizer_invoke_arn

  # Cognito authorizer
  provider_arns = local.use_cognito ? var.cognito_user_pool_arns : null
}

resource "aws_lambda_permission" "authorizer" {
  count = local.use_cognito ? 0 : 1

  statement_id  = "AllowAPIGatewayAuthorizer"
  action        = "lambda:InvokeFunction"
  function_name = var.authorizer_function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.this.execution_arn}/authorizers/${aws_api_gateway_authorizer.this.id}"
}

# ---------------------------------------------------------------------------
# Optional VPC Link (internal NLB upstream in AWS)
# ---------------------------------------------------------------------------

resource "aws_api_gateway_vpc_link" "this" {
  count = var.vpc_link_nlb_arn == null ? 0 : 1

  name        = "${var.name_prefix}-vpc-link"
  target_arns = [var.vpc_link_nlb_arn]
  tags        = var.tags
}

# ---------------------------------------------------------------------------
# Proxy resource: ANY /{proxy+} -> upstream
# ---------------------------------------------------------------------------

resource "aws_api_gateway_resource" "proxy" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_rest_api.this.root_resource_id
  path_part   = "{proxy+}"
}

resource "aws_api_gateway_method" "proxy" {
  rest_api_id   = aws_api_gateway_rest_api.this.id
  resource_id   = aws_api_gateway_resource.proxy.id
  http_method   = "ANY"
  authorization = local.use_cognito ? "COGNITO_USER_POOLS" : "CUSTOM"
  authorizer_id = aws_api_gateway_authorizer.this.id

  authorization_scopes = local.use_cognito ? var.cognito_authorization_scopes : null

  request_parameters = {
    "method.request.path.proxy" = true
  }
}

resource "aws_api_gateway_integration" "proxy" {
  rest_api_id             = aws_api_gateway_rest_api.this.id
  resource_id             = aws_api_gateway_resource.proxy.id
  http_method             = aws_api_gateway_method.proxy.http_method
  type                    = "HTTP_PROXY"
  integration_http_method = "ANY"
  uri                     = "${var.upstream_url}/{proxy}"

  connection_type = var.vpc_link_nlb_arn == null ? "INTERNET" : "VPC_LINK"
  connection_id   = var.vpc_link_nlb_arn == null ? null : aws_api_gateway_vpc_link.this[0].id

  request_parameters = {
    "integration.request.path.proxy" = "method.request.path.proxy"
  }
}

# Root path as well, so GET /<stage>/ also reaches the upstream.
resource "aws_api_gateway_method" "root" {
  rest_api_id   = aws_api_gateway_rest_api.this.id
  resource_id   = aws_api_gateway_rest_api.this.root_resource_id
  http_method   = "ANY"
  authorization = local.use_cognito ? "COGNITO_USER_POOLS" : "CUSTOM"
  authorizer_id = aws_api_gateway_authorizer.this.id

  authorization_scopes = local.use_cognito ? var.cognito_authorization_scopes : null
}

resource "aws_api_gateway_integration" "root" {
  rest_api_id             = aws_api_gateway_rest_api.this.id
  resource_id             = aws_api_gateway_rest_api.this.root_resource_id
  http_method             = aws_api_gateway_method.root.http_method
  type                    = "HTTP_PROXY"
  integration_http_method = "ANY"
  uri                     = var.upstream_url

  connection_type = var.vpc_link_nlb_arn == null ? "INTERNET" : "VPC_LINK"
  connection_id   = var.vpc_link_nlb_arn == null ? null : aws_api_gateway_vpc_link.this[0].id
}

# ---------------------------------------------------------------------------
# POST /oauth/token -> token service Lambda (local OAuth2 simulation, no auth)
# ---------------------------------------------------------------------------

resource "aws_api_gateway_resource" "oauth" {
  count = var.create_token_route ? 1 : 0

  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_rest_api.this.root_resource_id
  path_part   = "oauth"
}

resource "aws_api_gateway_resource" "token" {
  count = var.create_token_route ? 1 : 0

  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_resource.oauth[0].id
  path_part   = "token"
}

resource "aws_api_gateway_method" "token" {
  count = var.create_token_route ? 1 : 0

  rest_api_id   = aws_api_gateway_rest_api.this.id
  resource_id   = aws_api_gateway_resource.token[0].id
  http_method   = "POST"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "token" {
  count = var.create_token_route ? 1 : 0

  rest_api_id             = aws_api_gateway_rest_api.this.id
  resource_id             = aws_api_gateway_resource.token[0].id
  http_method             = aws_api_gateway_method.token[0].http_method
  type                    = "AWS_PROXY"
  integration_http_method = "POST"
  uri                     = var.token_service_invoke_arn
}

resource "aws_lambda_permission" "token_service" {
  count = var.create_token_route ? 1 : 0

  statement_id  = "AllowAPIGatewayToken"
  action        = "lambda:InvokeFunction"
  function_name = var.token_service_function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.this.execution_arn}/*/*"
}

# ---------------------------------------------------------------------------
# ANY /authz -> authorizer Lambda over HTTP (local enforcement path for
# ingress-nginx auth-url; not created in AWS environments)
# ---------------------------------------------------------------------------

resource "aws_api_gateway_resource" "authz" {
  count = var.expose_authz_route ? 1 : 0

  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_rest_api.this.root_resource_id
  path_part   = "authz"
}

resource "aws_api_gateway_method" "authz" {
  count = var.expose_authz_route ? 1 : 0

  rest_api_id   = aws_api_gateway_rest_api.this.id
  resource_id   = aws_api_gateway_resource.authz[0].id
  http_method   = "ANY"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "authz" {
  count = var.expose_authz_route ? 1 : 0

  rest_api_id             = aws_api_gateway_rest_api.this.id
  resource_id             = aws_api_gateway_resource.authz[0].id
  http_method             = aws_api_gateway_method.authz[0].http_method
  type                    = "AWS_PROXY"
  integration_http_method = "POST"
  uri                     = var.authorizer_invoke_arn
}

resource "aws_lambda_permission" "authz_http" {
  count = var.expose_authz_route ? 1 : 0

  statement_id  = "AllowAPIGatewayAuthzRoute"
  action        = "lambda:InvokeFunction"
  function_name = var.authorizer_function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.this.execution_arn}/*/*"
}

# ---------------------------------------------------------------------------
# Deployment + stage (access logs to CloudWatch)
# ---------------------------------------------------------------------------

resource "aws_api_gateway_deployment" "this" {
  rest_api_id = aws_api_gateway_rest_api.this.id

  triggers = {
    redeployment = sha1(jsonencode([
      aws_api_gateway_resource.proxy.id,
      aws_api_gateway_method.proxy.id,
      aws_api_gateway_integration.proxy.uri,
      aws_api_gateway_method.root.id,
      aws_api_gateway_integration.root.uri,
      aws_api_gateway_authorizer.this.id,
      var.token_service_invoke_arn,
      var.expose_authz_route,
    ]))
  }

  lifecycle {
    create_before_destroy = true
  }

  depends_on = [
    aws_api_gateway_integration.proxy,
    aws_api_gateway_integration.root,
    aws_api_gateway_integration.token,
    aws_api_gateway_integration.authz,
  ]
}

resource "aws_api_gateway_stage" "this" {
  rest_api_id   = aws_api_gateway_rest_api.this.id
  deployment_id = aws_api_gateway_deployment.this.id
  stage_name    = var.stage_name

  dynamic "access_log_settings" {
    for_each = var.access_log_group_arn == null ? [] : [1]
    content {
      destination_arn = var.access_log_group_arn
      format = jsonencode({
        requestId    = "$context.requestId"
        ip           = "$context.identity.sourceIp"
        requestTime  = "$context.requestTime"
        httpMethod   = "$context.httpMethod"
        resourcePath = "$context.resourcePath"
        status       = "$context.status"
        authorizer   = "$context.authorizer.principalId"
        latencyMs    = "$context.responseLatency"
      })
    }
  }

  tags = var.tags
}
