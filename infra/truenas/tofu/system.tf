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

# The network uses no IPv6. The setting "default" covers each interface that is created later, such
# as the bridge of a Docker network.
resource "truenas_tunable" "ipv6" {
  for_each = toset(["all", "default"])

  type    = "SYSCTL"
  var     = "net.ipv6.conf.${each.key}.disable_ipv6"
  value   = "1"
  comment = "Turn off IPv6"
  enabled = true
}

# The setting "all" also covers the loopback interface, where TrueNAS resolves localhost to ::1. Its
# own setting therefore has to follow.
resource "truenas_tunable" "ipv6_loopback" {
  type    = "SYSCTL"
  var     = "net.ipv6.conf.lo.disable_ipv6"
  value   = "0"
  comment = "Keep IPv6 on the loopback interface"
  enabled = true

  depends_on = [truenas_tunable.ipv6]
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
