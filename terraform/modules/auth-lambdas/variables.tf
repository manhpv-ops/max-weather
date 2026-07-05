variable "name_prefix" {
  description = "Prefix for all resource names, e.g. max-weather-local"
  type        = string
}

variable "jwt_secret" {
  description = "HS256 signing secret shared by the token service and authorizer"
  type        = string
  sensitive   = true
}

variable "jwt_issuer" {
  description = "Expected iss claim"
  type        = string
}

variable "jwt_audience" {
  description = "Expected aud claim"
  type        = string
}

variable "required_scope" {
  description = "OAuth2 scope required by the authorizer to allow the request"
  type        = string
  default     = "weather/read"
}

variable "create_token_service" {
  description = "Deploy the local OAuth2 token issuer (not needed when Cognito is used)"
  type        = bool
  default     = true
}

variable "token_ttl_seconds" {
  description = "Issued token lifetime"
  type        = number
  default     = 3600
}

variable "oauth_clients" {
  description = "Registered OAuth2 clients: id => { client_secret, scopes }"
  type = map(object({
    client_secret = string
    scopes        = list(string)
  }))
  default   = {}
  sensitive = true
}

variable "log_retention_days" {
  description = "CloudWatch log retention for the Lambda log groups"
  type        = number
  default     = 14
}

variable "tags" {
  type    = map(string)
  default = {}
}
