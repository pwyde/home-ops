# ens18 is left out, because OpenTofu reaches TrueNAS through its address.
import {
  for_each = var.truenas_restored ? toset(["br0"]) : toset([])

  to = truenas_network_interface.br0
  id = each.key
}

resource "truenas_network_interface" "br0" {
  name            = "br0"
  type            = "BRIDGE"
  description     = "Used by Docker networking"
  bridge_members  = ["ens19"]
  stp             = true
  enable_learning = true
  ipv4_dhcp       = false
  ipv6_auto       = false

  lifecycle {
    prevent_destroy = true
  }
}

import {
  to = truenas_network_config.this
  id = "network_config"
}

resource "truenas_network_config" "this" {
  hostname    = "truenas"
  domain      = "wyde.network"
  ipv4gateway = "192.168.20.1"
  nameserver1 = "192.168.20.1"
}
