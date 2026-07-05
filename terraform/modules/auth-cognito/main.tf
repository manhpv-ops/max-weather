# Cognito OAuth2 (client_credentials) for the real AWS environments. This is
# what the previous manual console setup should have been: user pool + hosted
# domain (token endpoint) + resource server with scopes + app clients, all in
# code so the tested configuration matches the committed configuration.

resource "aws_cognito_user_pool" "this" {
  name = "${var.name_prefix}-user-pool"

  admin_create_user_config {
    allow_admin_create_user_only = true # machine-to-machine only; no self sign-up
  }

  tags = var.tags
}

# Hosted domain — required for the /oauth2/token endpoint to exist.
resource "aws_cognito_user_pool_domain" "this" {
  domain       = var.domain_prefix
  user_pool_id = aws_cognito_user_pool.this.id
}

resource "aws_cognito_resource_server" "weather" {
  user_pool_id = aws_cognito_user_pool.this.id
  identifier   = var.resource_server_identifier
  name         = "Max Weather API"

  scope {
    scope_name        = "read"
    scope_description = "Read weather forecasts"
  }

  scope {
    scope_name        = "write"
    scope_description = "Manage weather data"
  }
}

# Primary machine-to-machine client used by frontend/backend integrations.
resource "aws_cognito_user_pool_client" "api_client" {
  name         = "${var.name_prefix}-api-client"
  user_pool_id = aws_cognito_user_pool.this.id

  generate_secret                      = true
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["client_credentials"]
  allowed_oauth_scopes                 = aws_cognito_resource_server.weather.scope_identifiers

  supported_identity_providers = ["COGNITO"]
}

# Deliberately scope-less client used to demonstrate the 403 (invalid scope) case.
resource "aws_cognito_user_pool_client" "no_scope_client" {
  name         = "${var.name_prefix}-noscope-client"
  user_pool_id = aws_cognito_user_pool.this.id

  generate_secret                      = true
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["client_credentials"]
  allowed_oauth_scopes                 = ["${var.resource_server_identifier}/write"]

  supported_identity_providers = ["COGNITO"]

  depends_on = [aws_cognito_resource_server.weather]
}
