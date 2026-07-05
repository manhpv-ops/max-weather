variable "repositories" {
  description = "Repository names to create, e.g. [\"max-weather/weather-api\"]"
  type        = list(string)
}

variable "keep_image_count" {
  type    = number
  default = 20
}

variable "tags" {
  type    = map(string)
  default = {}
}
