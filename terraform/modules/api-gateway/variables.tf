variable "name_prefix" {
  description = "Prefix for all resource names, e.g. max-weather-local"
  type        = string
}

variable "stage_name" {
  description = "API Gateway stage name (local / stg / prod)"
  type        = string
}

variable "upstream_url" {
  description = "Base URL of the ingress-nginx entry point the proxy integration targets"
  type        = string
}

variable "authorizer_type" {
  description = "TOKEN (custom Lambda authorizer) or COGNITO_USER_POOLS"
  type        = string
  default     = "TOKEN"

  validation {
    condition     = contains(["TOKEN", "COGNITO_USER_POOLS"], var.authorizer_type)
    error_message = "authorizer_type must be TOKEN or COGNITO_USER_POOLS."
  }
}

variable "authorizer_invoke_arn" {
  description = "Invoke ARN of the custom authorizer Lambda (TOKEN mode)"
  type        = string
  default     = null
}

variable "authorizer_function_name" {
  description = "Function name of the custom authorizer Lambda (TOKEN mode)"
  type        = string
  default     = null
}

variable "authorizer_result_ttl_seconds" {
  description = "Authorizer result cache TTL; 0 disables caching (useful while testing)"
  type        = number
  default     = 300
}

variable "cognito_user_pool_arns" {
  description = "Cognito user pool ARNs (COGNITO_USER_POOLS mode)"
  type        = list(string)
  default     = []
}

variable "cognito_authorization_scopes" {
  description = "OAuth2 scopes required on the proxy methods (COGNITO_USER_POOLS mode)"
  type        = list(string)
  default     = ["weather/read"]
}

variable "create_token_route" {
  description = "Create the POST /oauth/token route backed by the local token service Lambda"
  type        = bool
  default     = false
}

variable "token_service_invoke_arn" {
  description = "Invoke ARN of the local token service Lambda (create_token_route mode)"
  type        = string
  default     = null
}

variable "token_service_function_name" {
  type    = string
  default = null
}

variable "expose_authz_route" {
  description = "Expose the authorizer Lambda at /authz over HTTP (local ingress-nginx auth-url backend)"
  type        = bool
  default     = false
}

variable "vpc_link_nlb_arn" {
  description = "ARN of the internal NLB to attach via VPC Link; null for INTERNET integrations"
  type        = string
  default     = null
}

variable "access_log_group_arn" {
  description = "CloudWatch log group ARN for stage access logs; null disables"
  type        = string
  default     = null
}

variable "tags" {
  type    = map(string)
  default = {}
}
