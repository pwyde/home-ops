# The storage local comes with the installation, so OpenTofu imports it instead of creating it. It
# is disabled, because the storages below hold its content types on datasets of their own, so the
# web UI lists each content type once.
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

# Each directory storage below has its own dataset under rpool/data, which Ansible creates first.
# The tag storage of site.yaml sets is_mountpoint on them, which the provider does not offer.

# qcow2 files of the VM disks, with a record size of 64 KiB to match the cluster size of qcow2.
resource "proxmox_storage_directory" "nvme_images" {
  id      = "local-nvme-images"
  path    = "/data/images"
  content = ["images", "rootdir"]
}

# The dataset has a quota of 200 GiB. The storage keeps every backup, and the backup jobs prune
# them.
resource "proxmox_storage_directory" "nvme_backups" {
  id      = "local-nvme-backups"
  path    = "/data/backups"
  content = ["backup"]

  backups {
    keep_all = true
  }
}

# The only storage for ISO images, so that they do not depend on the TrueNAS VM.
resource "proxmox_storage_directory" "nvme_iso" {
  id      = "local-nvme-iso"
  path    = "/data/iso"
  content = ["import", "iso", "vztmpl"]
  shared  = false
}

# The NFS export belongs to the TrueNAS VM on this host. Proxmox VE mounts a new NFS storage at
# once, so this storage waits for nas_storage_enabled, which is set once the VM runs.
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
