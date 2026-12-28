variable "admin_email" {
  description = "E-mail address of the admin account."
  type        = string
}

variable "admin_first_name" {
  description = "First name of the admin account."
  type        = string
}

variable "admin_last_name" {
  description = "Last name of the admin account."
  type        = string
}

variable "nas_storage_enabled" {
  description = "Create the NFS storage and the weekly backup job, once the TrueNAS VM runs."
  type        = bool
  default     = false
}

variable "node_name" {
  description = "Name of the Proxmox VE node."
  type        = string
  default     = "pve"
}

variable "pve_endpoint" {
  description = "URL of the Proxmox VE API."
  type        = string
  default     = "https://pve.wyde.network:8006/"
}

variable "pve_insecure" {
  description = "Skip the TLS check, only while the host has no trusted certificate yet."
  type        = bool
  default     = false
}

variable "state_passphrase" {
  description = "Passphrase of the state encryption, at least 16 characters."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.state_passphrase) >= 16
    error_message = "The passphrase must have at least 16 characters."
  }
}

variable "truenas_restored" {
  description = "Manage the firewall and the daily backup of the TrueNAS VM after its restore."
  type        = bool
  default     = false
}

variable "truenas_vm_id" {
  description = "ID of the TrueNAS VM, which is restored from a backup and not managed here."
  type        = number
  default     = 105
}
