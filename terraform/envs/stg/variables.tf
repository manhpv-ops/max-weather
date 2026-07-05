variable "aws_region" {
  type    = string
  default = "ap-southeast-1"
}

variable "vpc_cidr" {
  type    = string
  default = "10.10.0.0/16"
}

variable "public_subnets" {
  type    = list(string)
  default = ["10.10.1.0/24", "10.10.2.0/24", "10.10.3.0/24"]
}

variable "private_subnets" {
  type    = list(string)
  default = ["10.10.11.0/24", "10.10.12.0/24", "10.10.13.0/24"]
}

variable "cluster_version" {
  type    = string
  default = "1.31"
}

# Staging runs a private-only control-plane endpoint (see main.tf), so there is
# no public CIDR allow-list to configure for this environment.

variable "node_groups" {
  type = map(object({
    instance_types = list(string)
    capacity_type  = string
    min_size       = number
    max_size       = number
    desired_size   = number
  }))
  default = {
    default = {
      instance_types = ["t3.medium"]
      capacity_type  = "SPOT" # staging tolerates SPOT interruptions
      min_size       = 2
      max_size       = 6
      desired_size   = 2
    }
  }
}

variable "cognito_domain_prefix" {
  description = "Globally unique Cognito hosted-UI domain prefix"
  type        = string
  default     = "max-weather-stg"
}
