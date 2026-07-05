# CloudWatch log groups (pre-created with retention so fluent-bit / API Gateway
# never auto-create unbounded groups) plus a basic 5xx alarm on the API stage.

resource "aws_cloudwatch_log_group" "app" {
  name              = "/${var.project}/${var.environment}/application"
  retention_in_days = var.log_retention_days
  tags              = var.tags
}

resource "aws_cloudwatch_log_group" "apigw_access" {
  name              = "/${var.project}/${var.environment}/apigw-access"
  retention_in_days = var.log_retention_days
  tags              = var.tags
}

resource "aws_cloudwatch_metric_alarm" "api_5xx" {
  count = var.api_name == null ? 0 : 1

  alarm_name          = "${var.project}-${var.environment}-api-5xx"
  alarm_description   = "Weather API returns elevated 5XX from API Gateway"
  namespace           = "AWS/ApiGateway"
  metric_name         = "5XXError"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 2
  threshold           = var.api_5xx_alarm_threshold
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    ApiName = var.api_name
  }

  tags = var.tags
}
