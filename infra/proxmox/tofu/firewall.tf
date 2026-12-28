locals {
  aliases = {
    "k8s-1" = {
      cidr    = "192.168.20.21"
      comment = "Kubernetes node, source address of all cluster traffic"
    }
    "local_network" = {
      cidr    = "192.168.20.10"
      comment = "Limits the built-in management access to the host itself"
    }
    "pc-admin"    = { cidr = "192.168.30.2", comment = "Admin PC" }
    "phone-admin" = { cidr = "192.168.30.20", comment = "Admin phone" }
    "pve"         = { cidr = "192.168.20.10", comment = "Proxmox VE host" }
    "traefik"     = { cidr = "192.168.20.97", comment = "Traefik on TrueNAS" }
    "truenas"     = { cidr = "192.168.20.15", comment = "TrueNAS VM" }
  }

  ipsets = {
    "nfs-clients" = {
      comment = "NFS clients of TrueNAS"
      members = { "dc/k8s-1" = "Kubernetes node", "dc/pve" = "Proxmox VE host" }
    }
    "web-clients" = {
      comment = "Clients of the TrueNAS web UI and Traefik"
      members = { "dc/k8s-1" = "Kubernetes node", "dc/phone-admin" = "Admin phone" }
    }
  }
}

resource "proxmox_virtual_environment_firewall_alias" "this" {
  for_each = local.aliases

  name    = each.key
  cidr    = each.value.cidr
  comment = each.value.comment
}

resource "proxmox_virtual_environment_firewall_ipset" "this" {
  for_each = local.ipsets

  name    = each.key
  comment = each.value.comment

  dynamic "cidr" {
    for_each = each.value.members
    content {
      name    = cidr.key
      comment = cidr.value
    }
  }

  depends_on = [proxmox_virtual_environment_firewall_alias.this]
}

resource "proxmox_cluster_firewall_security_group" "pve_icmp" {
  name    = "pve-icmp"
  comment = "Ping to the Proxmox VE host"

  rule {
    type    = "in"
    action  = "ACCEPT"
    macro   = "Ping"
    source  = ["dc/pc-admin"]
    log     = "nolog"
    comment = "Admin PC"
  }

  rule {
    type    = "in"
    action  = "ACCEPT"
    macro   = "Ping"
    source  = ["dc/k8s-1"]
    log     = "nolog"
    comment = "Blackbox probe"
  }

  depends_on = [proxmox_virtual_environment_firewall_alias.this]
}

resource "proxmox_cluster_firewall_security_group" "pve_management" {
  name    = "pve-management"
  comment = "Management of the Proxmox VE host"

  # 3128 is the SPICE proxy, which serves the console of a VM with a SPICE display (qxl). It accepts
  # only a ticket that the API on 8006 issues after a login.
  rule {
    type    = "in"
    action  = "ACCEPT"
    proto   = "tcp"
    dport   = ["8006", "22", "3128"]
    source  = ["dc/pc-admin"]
    log     = "nolog"
    comment = "Web UI, SSH and SPICE from the admin PC"
  }

  rule {
    type    = "in"
    action  = "ACCEPT"
    proto   = "tcp"
    dport   = ["8006"]
    source  = ["dc/phone-admin"]
    log     = "nolog"
    comment = "Web UI from the admin phone"
  }

  rule {
    type    = "in"
    action  = "ACCEPT"
    proto   = "tcp"
    dport   = ["8006"]
    source  = ["dc/k8s-1"]
    log     = "nolog"
    comment = "API for proxmox-mcp, the blackbox probe and Tailscale"
  }

  depends_on = [proxmox_virtual_environment_firewall_alias.this]
}

resource "proxmox_cluster_firewall_security_group" "pve_monitoring" {
  name    = "pve-monitoring"
  comment = "Metrics of the Proxmox VE host"

  rule {
    type    = "in"
    action  = "ACCEPT"
    proto   = "tcp"
    dport   = ["9100", "9633"]
    source  = ["dc/k8s-1"]
    log     = "nolog"
    comment = "node-exporter and smartctl-exporter"
  }

  depends_on = [proxmox_virtual_environment_firewall_alias.this]
}

resource "proxmox_cluster_firewall_security_group" "truenas_admin" {
  name    = "truenas-admin"
  comment = "Administration of TrueNAS"

  rule {
    type    = "in"
    action  = "ACCEPT"
    source  = ["dc/pc-admin"]
    log     = "nolog"
    comment = "Every service from the admin PC"
  }

  depends_on = [proxmox_virtual_environment_firewall_alias.this]
}

resource "proxmox_cluster_firewall_security_group" "truenas_monitoring" {
  name    = "truenas-monitoring"
  comment = "Monitoring of TrueNAS"

  rule {
    type    = "in"
    action  = "ACCEPT"
    macro   = "Ping"
    source  = ["dc/k8s-1"]
    log     = "nolog"
    comment = "Blackbox probes of TrueNAS and Traefik"
  }

  rule {
    type    = "in"
    action  = "ACCEPT"
    proto   = "tcp"
    dport   = ["9100", "9633", "8080", "9120"]
    source  = ["dc/k8s-1"]
    dest    = ["dc/truenas"]
    log     = "nolog"
    comment = "node-exporter, smartctl-exporter, cAdvisor and Doco-CD"
  }

  depends_on = [proxmox_virtual_environment_firewall_alias.this]
}

resource "proxmox_cluster_firewall_security_group" "truenas_nfs" {
  name    = "truenas-nfs"
  comment = "NFS exports of TrueNAS"

  rule {
    type    = "in"
    action  = "ACCEPT"
    proto   = "tcp"
    dport   = ["2049"]
    source  = ["+dc/nfs-clients"]
    dest    = ["dc/truenas"]
    log     = "nolog"
    comment = "NFSv4"
  }

  rule {
    type    = "in"
    action  = "ACCEPT"
    proto   = "tcp"
    dport   = ["111"]
    source  = ["dc/pve"]
    dest    = ["dc/truenas"]
    log     = "nolog"
    comment = "rpcbind, for the NFS storage check of Proxmox VE"
  }

  depends_on = [proxmox_virtual_environment_firewall_ipset.this]
}

resource "proxmox_cluster_firewall_security_group" "truenas_web" {
  name    = "truenas-web"
  comment = "Web UI of TrueNAS and Traefik"

  rule {
    type    = "in"
    action  = "ACCEPT"
    proto   = "tcp"
    dport   = ["80", "443"]
    source  = ["+dc/web-clients"]
    dest    = ["dc/truenas"]
    log     = "nolog"
    comment = "TrueNAS web UI and API"
  }

  rule {
    type    = "in"
    action  = "ACCEPT"
    proto   = "tcp"
    dport   = ["80", "443"]
    source  = ["+dc/web-clients"]
    dest    = ["dc/traefik"]
    log     = "nolog"
    comment = "Services behind Traefik, such as S3 and metrics"
  }

  depends_on = [proxmox_virtual_environment_firewall_ipset.this]
}

# Host: the security groups apply only to the Server network on vmbr0.20.
resource "proxmox_node_firewall" "pve" {
  node_name    = var.node_name
  enabled      = true
  nosmurfs     = true
  tcpflags     = true
  log_level_in = "info"
}

resource "proxmox_virtual_environment_firewall_rules" "pve" {
  node_name = var.node_name

  rule {
    security_group = proxmox_cluster_firewall_security_group.pve_management.name
    iface          = "vmbr0.20"
  }

  rule {
    security_group = proxmox_cluster_firewall_security_group.pve_monitoring.name
    iface          = "vmbr0.20"
  }

  rule {
    security_group = proxmox_cluster_firewall_security_group.pve_icmp.name
    iface          = "vmbr0.20"
  }
}

# TrueNAS VM: these resources need the VM, so they wait for truenas_restored. The firewall file
# that the restore brings back is deleted before, because the provider would add its rules to
# the existing ones.
resource "proxmox_virtual_environment_firewall_options" "truenas" {
  count = var.truenas_restored ? 1 : 0

  node_name     = var.node_name
  vm_id         = var.truenas_vm_id
  enabled       = true
  input_policy  = "DROP"
  output_policy = "ACCEPT"
  log_level_in  = "info"
  # Traefik answers with the MAC address of a bridge inside TrueNAS.
  macfilter = false
  # TrueNAS has a static address. Unset, the firewall would allow DHCP, although the documentation
  # gives 0 as the default.
  dhcp = false
  # Would need every address of TrueNAS and its apps in an IP set, because the IP set of a VM gets
  # no addresses on its own.
  ipfilter = false
  # Unlike the default, because the networks use no IPv6.
  ndp = false
  # Matches the unset value, written out for clarity.
  radv = false
}

resource "proxmox_virtual_environment_firewall_rules" "truenas" {
  count = var.truenas_restored ? 1 : 0

  node_name = var.node_name
  vm_id     = var.truenas_vm_id

  rule {
    security_group = proxmox_cluster_firewall_security_group.truenas_admin.name
  }

  rule {
    security_group = proxmox_cluster_firewall_security_group.truenas_nfs.name
  }

  rule {
    security_group = proxmox_cluster_firewall_security_group.truenas_web.name
  }

  rule {
    security_group = proxmox_cluster_firewall_security_group.truenas_monitoring.name
  }
}

# Turned on last: the datacenter firewall activates every rule above, and the alias local_network
# limits the built-in management access to the host itself. The policies are the fallback of
# pve-firewall, written out because the input policy decides the fate of every packet that no rule
# allows.
resource "proxmox_virtual_environment_cluster_firewall" "this" {
  enabled       = true
  input_policy  = "DROP"
  output_policy = "ACCEPT"

  depends_on = [
    proxmox_virtual_environment_firewall_alias.this,
    proxmox_virtual_environment_firewall_rules.pve,
    proxmox_virtual_environment_firewall_rules.truenas,
    proxmox_node_firewall.pve,
    proxmox_virtual_environment_firewall_options.truenas,
  ]
}
