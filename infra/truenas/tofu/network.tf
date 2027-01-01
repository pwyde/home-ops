# The interface is hardware, so OpenTofu can only import it.
import {
  to = truenas_network_interface.ens18
  id = "ens18"
}

resource "truenas_network_interface" "ens18" {
  name      = "ens18"
  type      = "PHYSICAL"
  ipv4_dhcp = false
  ipv6_auto = false

  # Outgoing connections use the first address. Traefik publishes its ports on the second one.
  aliases = [
    { address = "192.168.20.15", netmask = 24 },
    { address = "192.168.20.16", netmask = 24 },
  ]
}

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
