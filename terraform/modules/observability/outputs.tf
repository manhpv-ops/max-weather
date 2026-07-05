output "app_log_group_name" {
  value = aws_cloudwatch_log_group.app.name
}

output "app_log_group_arn" {
  value = aws_cloudwatch_log_group.app.arn
}

output "apigw_access_log_group_arn" {
  value = aws_cloudwatch_log_group.apigw_access.arn
}
