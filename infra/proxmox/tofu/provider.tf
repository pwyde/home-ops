# The API token comes from the environment variable PROXMOX_VE_API_TOKEN, in the form
# tofu@pve!<token name>=<secret>. No resource here needs SSH access to the host.
provider "proxmox" {
  endpoint = var.pve_endpoint
  insecure = var.pve_insecure
}
