variable "project" {
  type    = string
  default = "max-weather"
}

variable "environment" {
  description = "stg | prod"
  type        = string
}

variable "aws_region" {
  type = string
}

# --- network ---

variable "vpc_cidr" {
  type = string
}

variable "public_subnets" {
  type = list(string)
}

variable "private_subnets" {
  type = list(string)
}

variable "single_nat_gateway" {
  type    = bool
  default = true
}

# --- eks ---

variable "cluster_version" {
  type    = string
  default = "1.31"
}

variable "endpoint_public_access" {
  type    = bool
  default = true
}

variable "endpoint_public_access_cidrs" {
  type    = list(string)
  default = ["0.0.0.0/0"]
}

variable "node_groups" {
  type = map(object({
    instance_types = list(string)
    capacity_type  = string
    min_size       = number
    max_size       = number
    desired_size   = number
  }))
}

# --- bastion ---

variable "enable_bastion" {
  description = "Create an SSM-managed bastion for reaching the private EKS API server. Required when endpoint_public_access = false."
  type        = bool
  default     = false
}

variable "bastion_instance_type" {
  type    = string
  default = "t3.small"
}

# --- auth / observability ---

variable "cognito_domain_prefix" {
  type = string
}

variable "log_retention_days" {
  type    = number
  default = 30
}

variable "extra_tags" {
  type    = map(string)
  default = {}
}
