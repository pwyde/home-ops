# The API token comes from PROXMOX_VE_API_TOKEN.
provider "proxmox" {
  endpoint = var.pve_endpoint
  insecure = var.pve_insecure
}
