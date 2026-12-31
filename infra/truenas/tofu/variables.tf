variable "state_passphrase" {
  description = "Passphrase of the state encryption, at least 16 characters."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.state_passphrase) >= 16
    error_message = "The passphrase must have at least 16 characters."
  }
}

variable "truenas_endpoint" {
  description = "URL of the TrueNAS API."
  type        = string
  default     = "wss://nas.wyde.network/api/current"
}

variable "truenas_username" {
  description = "Name of the TrueNAS user that owns the API key."
  type        = string
  default     = "tofu"
}
