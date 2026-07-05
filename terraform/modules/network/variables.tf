variable "name_prefix" {
  type = string
}

variable "cluster_name" {
  description = "EKS cluster name used for subnet auto-discovery tags"
  type        = string
}

variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "az_count" {
  type    = number
  default = 3
}

variable "public_subnets" {
  type    = list(string)
  default = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
}

variable "private_subnets" {
  type    = list(string)
  default = ["10.0.11.0/24", "10.0.12.0/24", "10.0.13.0/24"]
}

variable "single_nat_gateway" {
  description = "One shared NAT gateway (cheaper) vs one per AZ (highly available)"
  type        = bool
  default     = true
}

variable "tags" {
  type    = map(string)
  default = {}
}
