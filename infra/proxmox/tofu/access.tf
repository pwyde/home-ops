# root@pam comes with the installation and is not managed here. Ansible creates the account of
# OpenTofu itself, tofu@pve, and its API token.

resource "proxmox_virtual_environment_group" "admins" {
  group_id = "admins"
  comment  = "System administrators"
}

resource "proxmox_virtual_environment_role" "proxmox_mcp" {
  role_id = "ProxmoxMCP"
  privileges = [
    "Datastore.Allocate",
    "Datastore.AllocateSpace",
    "Datastore.AllocateTemplate",
    "Datastore.Audit",
    "Mapping.Audit",
    "Mapping.Use",
    "Pool.Allocate",
    "Pool.Audit",
    "SDN.Audit",
    "SDN.Use",
    "Sys.AccessNetwork",
    "Sys.Audit",
    "Sys.Modify",
    "Sys.Syslog",
    "VM.Allocate",
    "VM.Audit",
    "VM.Backup",
    "VM.Clone",
    "VM.Config.CDROM",
    "VM.Config.CPU",
    "VM.Config.Cloudinit",
    "VM.Config.Disk",
    "VM.Config.HWType",
    "VM.Config.Memory",
    "VM.Config.Network",
    "VM.Config.Options",
    "VM.GuestAgent.Audit",
    "VM.PowerMgmt",
    "VM.Snapshot",
    "VM.Snapshot.Rollback",
  ]
}

resource "proxmox_virtual_environment_role" "proxmox_mcp_notifications" {
  role_id    = "ProxmoxMCPNotifications"
  privileges = ["Mapping.Audit", "Mapping.Modify"]
}

# The Linux account comes from Ansible.
resource "proxmox_virtual_environment_user" "admin" {
  user_id    = "patrik@pam"
  email      = var.admin_email
  first_name = var.admin_first_name
  last_name  = var.admin_last_name
  groups     = [proxmox_virtual_environment_group.admins.group_id]
}

resource "proxmox_virtual_environment_user" "proxmox_mcp" {
  user_id = "proxmox-mcp@pve"
  comment = "MCP server in the Kubernetes cluster"
}

resource "proxmox_user_token" "proxmox_mcp" {
  user_id               = proxmox_virtual_environment_user.proxmox_mcp.user_id
  token_name            = "mcp"
  comment               = "proxmox-mcp in the ai namespace"
  privileges_separation = false
}

resource "proxmox_acl" "admins" {
  path      = "/"
  group_id  = proxmox_virtual_environment_group.admins.group_id
  role_id   = "Administrator"
  propagate = true
}

resource "proxmox_acl" "proxmox_mcp" {
  path      = "/"
  user_id   = proxmox_virtual_environment_user.proxmox_mcp.user_id
  role_id   = proxmox_virtual_environment_role.proxmox_mcp.role_id
  propagate = true
}

resource "proxmox_acl" "proxmox_mcp_notifications" {
  path      = "/mapping/notifications"
  user_id   = proxmox_virtual_environment_user.proxmox_mcp.user_id
  role_id   = proxmox_virtual_environment_role.proxmox_mcp_notifications.role_id
  propagate = true
}
