variable "name_prefix" {
  type = string
}

variable "domain_prefix" {
  description = "Globally unique Cognito hosted domain prefix"
  type        = string
}

variable "resource_server_identifier" {
  type    = string
  default = "weather"
}

variable "aws_region" {
  type = string
}

variable "tags" {
  type    = map(string)
  default = {}
}
