variable "project" {
  type = string
}

variable "environment" {
  type = string
}

variable "log_retention_days" {
  type    = number
  default = 30
}

variable "api_name" {
  description = "API Gateway name for the 5xx alarm; null to skip the alarm"
  type        = string
  default     = null
}

variable "api_5xx_alarm_threshold" {
  type    = number
  default = 10
}

variable "tags" {
  type    = map(string)
  default = {}
}
