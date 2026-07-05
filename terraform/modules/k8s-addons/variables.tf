variable "enable_ingress_nginx" {
  type    = bool
  default = true
}

variable "ingress_nginx_version" {
  type    = string
  default = "4.11.3"
}

variable "ingress_nginx_values" {
  type    = list(string)
  default = []
}

variable "enable_metrics_server" {
  type    = bool
  default = true
}

variable "metrics_server_version" {
  type    = string
  default = "3.12.2"
}

variable "metrics_server_values" {
  type    = list(string)
  default = []
}

variable "enable_cluster_autoscaler" {
  type    = bool
  default = false
}

variable "cluster_autoscaler_version" {
  type    = string
  default = "9.43.2"
}

variable "cluster_autoscaler_values" {
  type    = list(string)
  default = []
}

variable "enable_fluent_bit" {
  type    = bool
  default = true
}

variable "fluent_bit_version" {
  type    = string
  default = "0.1.34"
}

variable "fluent_bit_values" {
  type    = list(string)
  default = []
}
