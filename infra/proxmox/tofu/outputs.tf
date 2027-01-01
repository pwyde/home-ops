# store-mcp-token.sh reads both outputs.

output "proxmox_mcp_token_id" {
  description = "ID of the API token of proxmox-mcp@pve."
  value       = proxmox_user_token.proxmox_mcp.id
}

output "proxmox_mcp_token_value" {
  description = "Value of the API token of proxmox-mcp@pve, in the form <token ID>=<secret>."
  value       = proxmox_user_token.proxmox_mcp.value
  sensitive   = true
}
