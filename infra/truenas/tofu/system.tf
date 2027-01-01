locals {
  sysctls = {
    # Buffer sizes of a TCP connection in bytes: minimum, default and maximum.
    "net.ipv4.tcp_rmem" = { id = 1, value = "4096 524288 16777216", comment = "" }
    "net.ipv4.tcp_wmem" = { id = 2, value = "4096 16384 16777216", comment = "" }
    # Both network interfaces are in the same network, and each of them would otherwise answer ARP
    # requests for the address of the other one.
    "net.ipv4.conf.all.arp_ignore" = {
      id      = 3
      value   = "1"
      comment = "Only answer on the port that holds the address"
    }
    "net.ipv4.conf.all.arp_announce" = {
      id      = 4
      value   = "2"
      comment = "Use the right port's address when asking"
    }
  }
}

import {
  for_each = var.truenas_restored ? local.sysctls : {}

  to = truenas_tunable.sysctl[each.key]
  id = tostring(each.value.id)
}

resource "truenas_tunable" "sysctl" {
  for_each = local.sysctls

  type    = "SYSCTL"
  var     = each.key
  value   = each.value.value
  comment = each.value.comment
  enabled = true
}

data "truenas_ntp_server" "restored" {
  count = var.truenas_restored ? 1 : 0

  address = "pool.ntp.org"
}

import {
  for_each = data.truenas_ntp_server.restored

  to = truenas_ntp_server.this
  id = tostring(each.value.id)
}

resource "truenas_ntp_server" "this" {
  address = "pool.ntp.org"
  iburst  = true
  minpoll = 6
  maxpoll = 10
}
