# OAuth2 simulation Lambdas: token service (client_credentials issuer) and the
# custom JWT authorizer. Both are packaged from the same src/ tree.

data "archive_file" "package" {
  type        = "zip"
  source_dir  = "${path.module}/src"
  output_path = "${path.module}/.build/auth-lambdas.zip"
}

resource "aws_iam_role" "lambda" {
  name = "${var.name_prefix}-auth-lambda"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "basic_execution" {
  role       = aws_iam_role.lambda.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

locals {
  common_env = {
    JWT_SECRET   = var.jwt_secret
    JWT_ISSUER   = var.jwt_issuer
    JWT_AUDIENCE = var.jwt_audience
  }
}

resource "aws_lambda_function" "authorizer" {
  function_name    = "${var.name_prefix}-authorizer"
  role             = aws_iam_role.lambda.arn
  runtime          = "python3.12"
  handler          = "authorizer.handler"
  filename         = data.archive_file.package.output_path
  source_code_hash = data.archive_file.package.output_base64sha256
  timeout          = 10

  environment {
    variables = merge(local.common_env, { REQUIRED_SCOPE = var.required_scope })
  }

  tags = var.tags
}

resource "aws_lambda_function" "token_service" {
  count = var.create_token_service ? 1 : 0

  function_name    = "${var.name_prefix}-token-service"
  role             = aws_iam_role.lambda.arn
  runtime          = "python3.12"
  handler          = "token_service.handler"
  filename         = data.archive_file.package.output_path
  source_code_hash = data.archive_file.package.output_base64sha256
  timeout          = 10

  environment {
    variables = merge(local.common_env, {
      TOKEN_TTL_SECONDS = tostring(var.token_ttl_seconds)
      OAUTH_CLIENTS     = jsonencode(var.oauth_clients)
    })
  }

  tags = var.tags
}

resource "aws_cloudwatch_log_group" "authorizer" {
  name              = "/aws/lambda/${aws_lambda_function.authorizer.function_name}"
  retention_in_days = var.log_retention_days
  tags              = var.tags
}

resource "aws_cloudwatch_log_group" "token_service" {
  count             = var.create_token_service ? 1 : 0
  name              = "/aws/lambda/${aws_lambda_function.token_service[0].function_name}"
  retention_in_days = var.log_retention_days
  tags              = var.tags
}
