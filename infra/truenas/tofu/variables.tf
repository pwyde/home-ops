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

variable "truenas_restored" {
  description = "Import the tasks and system settings. False on a fresh TrueNAS, which lacks them."
  type        = bool
  default     = true
}

variable "smart_test_disks" {
  description = "Identifiers of the disks that the S.M.A.R.T. tests cover, as a JSON list."
  type        = string
  sensitive   = true

  validation {
    condition     = can([for disk in jsondecode(var.smart_test_disks) : regex("^{\\w+}", disk)])
    error_message = "The value must be a JSON list of disk identifiers, such as [\"{serial}ABC\"]."
  }
}

variable "cloudflare_api_token" {
  description = "Cloudflare API token for the DNS challenge of the UI certificate."
  type        = string
  sensitive   = true
}

variable "smtp_username" {
  description = "User name at the SMTP server."
  type        = string
  sensitive   = true
}

variable "smtp_password" {
  description = "Password at the SMTP server."
  type        = string
  sensitive   = true
}

variable "mail_from_address" {
  description = "Sender address of the e-mails."
  type        = string
  sensitive   = true
}

variable "mail_from_name" {
  description = "Sender name of the e-mails."
  type        = string
  sensitive   = true
}

variable "alert_email" {
  description = "Address that receives the alerts."
  type        = string
  sensitive   = true
}
