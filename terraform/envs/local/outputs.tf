output "rest_api_id" {
  value = module.api_gateway.rest_api_id
}

# LocalStack path-style invoke URL (reachable from the host machine).
output "api_base_url" {
  value = "${var.localstack_endpoint}/restapis/${module.api_gateway.rest_api_id}/local/_user_request_"
}

output "token_url" {
  value = "${var.localstack_endpoint}/restapis/${module.api_gateway.rest_api_id}/local/_user_request_/oauth/token"
}

# Path used by ingress-nginx auth-url (scripts prepend the in-cluster LocalStack endpoint).
output "authz_path" {
  value = "/restapis/${module.api_gateway.rest_api_id}/local/_user_request_/authz"
}

output "app_log_group_name" {
  value = module.observability.app_log_group_name
}

output "authorizer_function_name" {
  value = module.auth_lambdas.authorizer_function_name
}
