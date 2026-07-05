variable "name_prefix" {
  description = "e.g. max-weather-prod"
  type        = string
}

variable "vpc_id" {
  type = string
}

variable "subnet_id" {
  description = "Private subnet to place the bastion in"
  type        = string
}

variable "instance_type" {
  type    = string
  default = "t3.small"
}

variable "instance_policy_arns" {
  description = "IAM managed policies for the terraform-runner instance profile. Defaults to AdministratorAccess for a working runner; scope down for production."
  type        = list(string)
  default     = ["arn:aws:iam::aws:policy/AdministratorAccess"]
}

variable "kubectl_version" {
  description = "kubectl version installed on the host (match the cluster)"
  type        = string
  default     = "1.31.0"
}

variable "terraform_version" {
  type    = string
  default = "1.9.8"
}

variable "tags" {
  type    = map(string)
  default = {}
}
