variable "host_port" {
  description = "Host TCP port for the HTTP API. Choose a free, unprivileged local port."
  type        = number
  default     = 8080

  validation {
    condition     = var.host_port >= 1024 && var.host_port <= 65535
    error_message = "Use an unprivileged TCP port between 1024 and 65535."
  }
}

variable "environment" {
  description = "Short label to distinguish your local stack (example: dev)."
  type        = string
  default     = "dev"
}

variable "api_image" {
  description = "Explicitly tagged local image built from ./app."
  type        = string
  default     = "cs454-project3-api:1.0"
}

variable "redis_image" {
  description = "Explicitly tagged Redis image (do not use latest)."
  type        = string
  default     = "redis:7-alpine"
}