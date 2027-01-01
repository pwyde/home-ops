# The services and their settings exist on every TrueNAS installation, so their import needs no
# condition. OpenTofu never deletes them. A setting that is not listed keeps its current value.
import {
  for_each = toset(["cifs", "nfs", "ssh"])

  to = truenas_service.this[each.key]
  id = each.key
}

resource "truenas_service" "this" {
  for_each = toset(["cifs", "nfs", "ssh"])

  name    = each.key
  enabled = true
  running = true
}

import {
  to = truenas_nfs_config.this
  id = "nfs_config"
}

resource "truenas_nfs_config" "this" {
  protocols     = ["NFSV3", "NFSV4"]
  allow_nonroot = true
  mountd_log    = false
}

import {
  to = truenas_smb_config.this
  id = "smb_config"
}

resource "truenas_smb_config" "this" {
  netbiosname      = "TRUENAS"
  netbiosalias     = ["NAS"]
  workgroup        = "WORKGROUP"
  description      = "TrueNAS SCALE Server"
  bindip           = ["192.168.20.15"]
  localmaster      = true
  minimum_protocol = "SMB2"
  ntlmv1_auth      = false
  admin_group      = "admin"
  filemask         = "0660"
  dirmask          = "0770"
}

import {
  to = truenas_ssh_config.this
  id = "ssh_config"
}

resource "truenas_ssh_config" "this" {
  passwordauth          = false
  password_login_groups = []
  tcpfwd                = false
  weak_ciphers          = ["AES128-CBC"]
  sftp_log_level        = "INFO"
  sftp_log_facility     = "AUTH"
}
