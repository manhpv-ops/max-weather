variable "aws_region" {
  type    = string
  default = "ap-southeast-1"
}

variable "vpc_cidr" {
  type    = string
  default = "10.20.0.0/16"
}

variable "public_subnets" {
  type    = list(string)
  default = ["10.20.1.0/24", "10.20.2.0/24", "10.20.3.0/24"]
}

variable "private_subnets" {
  type    = list(string)
  default = ["10.20.11.0/24", "10.20.12.0/24", "10.20.13.0/24"]
}

variable "cluster_version" {
  type    = string
  default = "1.31"
}

# Production runs a private-only control-plane endpoint (see main.tf); the API
# server is reached only through the bastion, so there is no public CIDR
# allow-list to configure for this environment.

variable "node_groups" {
  type = map(object({
    instance_types = list(string)
    capacity_type  = string
    min_size       = number
    max_size       = number
    desired_size   = number
  }))
  # Production: on-demand baseline sized for the 24/7 requirement, with a SPOT
  # group for burst capacity (morning traffic peaks) that cluster-autoscaler
  # grows into.
  default = {
    baseline = {
      instance_types = ["m6i.large"]
      capacity_type  = "ON_DEMAND"
      min_size       = 3
      max_size       = 6
      desired_size   = 3
    }
    burst = {
      instance_types = ["m6i.large", "m5.large"]
      capacity_type  = "SPOT"
      min_size       = 0
      max_size       = 9
      desired_size   = 0
    }
  }
}

variable "cognito_domain_prefix" {
  type    = string
  default = "max-weather-prod"
}
