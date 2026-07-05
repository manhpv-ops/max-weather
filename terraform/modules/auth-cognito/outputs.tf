output "user_pool_arn" {
  value = aws_cognito_user_pool.this.arn
}

output "user_pool_id" {
  value = aws_cognito_user_pool.this.id
}

output "token_endpoint" {
  value = "https://${aws_cognito_user_pool_domain.this.domain}.auth.${var.aws_region}.amazoncognito.com/oauth2/token"
}

output "api_client_id" {
  value = aws_cognito_user_pool_client.api_client.id
}

output "api_client_secret" {
  value     = aws_cognito_user_pool_client.api_client.client_secret
  sensitive = true
}

output "no_scope_client_id" {
  value = aws_cognito_user_pool_client.no_scope_client.id
}

output "no_scope_client_secret" {
  value     = aws_cognito_user_pool_client.no_scope_client.client_secret
  sensitive = true
}

output "authorization_scopes" {
  value = ["${var.resource_server_identifier}/read"]
}
