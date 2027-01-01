# Comes with the installation. The storages below replace it.
import {
  to = proxmox_storage_directory.local
  id = "local"
}

resource "proxmox_storage_directory" "local" {
  id      = "local"
  path    = "/var/lib/vz"
  content = ["backup", "import", "iso", "vztmpl"]
  disable = true

  backups {
    keep_all = true
  }
}

# Ansible creates a dataset for each storage below and sets is_mountpoint, which the provider does
# not offer.

resource "proxmox_storage_directory" "nvme_images" {
  id      = "local-nvme-images"
  path    = "/data/images"
  content = ["images", "rootdir"]
}

# The backup jobs prune the backups, so the storage keeps all of them.
resource "proxmox_storage_directory" "nvme_backups" {
  id      = "local-nvme-backups"
  path    = "/data/backups"
  content = ["backup"]

  backups {
    keep_all = true
  }
}

resource "proxmox_storage_directory" "nvme_iso" {
  id      = "local-nvme-iso"
  path    = "/data/iso"
  content = ["import", "iso", "vztmpl"]
  shared  = false
}

# Proxmox VE mounts a new NFS storage at once, so the TrueNAS VM has to run first.
resource "proxmox_storage_nfs" "nas_backups" {
  count = var.nas_storage_enabled ? 1 : 0

  id      = "nas-hdd-backups"
  server  = "192.168.20.15"
  export  = "/mnt/hdd-data/ProxmoxVE"
  options = "vers=4.2"
  content = ["backup"]

  backups {
    keep_all = true
  }
}
