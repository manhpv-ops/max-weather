output "api_invoke_url" {
  value = module.platform.api_invoke_url
}

output "token_endpoint" {
  value = module.platform.token_endpoint
}

output "api_client_id" {
  value = module.platform.api_client_id
}

output "cluster_name" {
  value = module.platform.cluster_name
}

output "bastion_instance_id" {
  description = "aws ssm start-session --target <id>"
  value       = module.platform.bastion_instance_id
}

output "app_log_group_name" {
  value = module.platform.app_log_group_name
}
