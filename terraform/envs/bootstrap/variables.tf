variable "aws_region" {
  type    = string
  default = "ap-southeast-1"
}

variable "state_bucket_name" {
  description = "Globally unique S3 bucket for Terraform state"
  type        = string
}

variable "lock_table_name" {
  type    = string
  default = "max-weather-tf-lock"
}
