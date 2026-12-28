# The token value exists only after its creation. store-mcp-token.sh stores its secret in the
# password vault.

output "proxmox_mcp_token_id" {
  description = "ID of the API token of proxmox-mcp@pve."
  value       = proxmox_user_token.proxmox_mcp.id
}

output "proxmox_mcp_token_value" {
  description = "Value of the API token of proxmox-mcp@pve, in the form <token ID>=<secret>."
  value       = proxmox_user_token.proxmox_mcp.value
  sensitive   = true
}
