output "cluster_name" {
  value = module.eks.cluster_name
}

output "cluster_endpoint" {
  value = module.eks.cluster_endpoint
}

output "bastion_instance_id" {
  description = "SSM target for the ops host: aws ssm start-session --target <id>"
  value       = var.enable_bastion ? module.bastion[0].instance_id : null
}

output "cluster_certificate_authority_data" {
  value = module.eks.cluster_certificate_authority_data
}

output "api_invoke_url" {
  value = module.api_gateway.invoke_url
}

output "token_endpoint" {
  value = module.auth_cognito.token_endpoint
}

output "api_client_id" {
  value = module.auth_cognito.api_client_id
}

output "api_client_secret" {
  value     = module.auth_cognito.api_client_secret
  sensitive = true
}

output "no_scope_client_id" {
  value = module.auth_cognito.no_scope_client_id
}

output "no_scope_client_secret" {
  value     = module.auth_cognito.no_scope_client_secret
  sensitive = true
}

output "app_log_group_name" {
  value = module.observability.app_log_group_name
}
