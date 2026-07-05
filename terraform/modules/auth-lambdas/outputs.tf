output "authorizer_function_name" {
  value = aws_lambda_function.authorizer.function_name
}

output "authorizer_invoke_arn" {
  value = aws_lambda_function.authorizer.invoke_arn
}

output "token_service_function_name" {
  value = var.create_token_service ? aws_lambda_function.token_service[0].function_name : null
}

output "token_service_invoke_arn" {
  value = var.create_token_service ? aws_lambda_function.token_service[0].invoke_arn : null
}
