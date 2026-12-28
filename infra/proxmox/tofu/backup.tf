# Settings of both jobs. snapshot is the default mode, written out for clarity. compress and
# notes_template are not defaults of the API, which compresses nothing and writes no notes; only the
# web UI fills them in.
locals {
  backup_defaults = {
    vmid           = [tostring(var.truenas_vm_id)]
    mode           = "snapshot"
    compress       = "zstd"
    notes_template = "{{guestname}}"
    # The notification system sends through the SMTP target. The default matcher, which Ansible
    # configures, passes only failed backups.
    notification_mode = "notification-system"
  }
}

# Daily backup to the NVMe pool, for quick restores. It waits for the restore of the VM.
resource "proxmox_backup_job" "daily" {
  count = var.truenas_restored ? 1 : 0

  id                = "backup-daily"
  schedule          = "21:00"
  storage           = proxmox_storage_directory.nvme_backups.id
  enabled           = true
  vmid              = local.backup_defaults.vmid
  mode              = local.backup_defaults.mode
  compress          = local.backup_defaults.compress
  notes_template    = local.backup_defaults.notes_template
  notification_mode = local.backup_defaults.notification_mode
  prune_backups     = { "keep-daily" = "3" }

  # The target is as fast as the source, so a fleecing image would gain nothing.
  fleecing = {
    enabled = false
  }
}

# Weekly backup to the NAS, which survives the loss of the NVMe pool. It needs the NFS storage, so
# it waits for nas_storage_enabled, which implies a restored VM.
resource "proxmox_backup_job" "weekly" {
  count = var.nas_storage_enabled ? 1 : 0

  id                = "backup-weekly"
  schedule          = "sun 01:00"
  storage           = proxmox_storage_nfs.nas_backups[0].id
  enabled           = true
  repeat_missed     = true
  vmid              = local.backup_defaults.vmid
  mode              = local.backup_defaults.mode
  compress          = local.backup_defaults.compress
  notes_template    = local.backup_defaults.notes_template
  notification_mode = local.backup_defaults.notification_mode
  prune_backups     = { "keep-weekly" = "1" }

  # The target lies on the HDDs of the VM that is backed up. Fleecing keeps the old data of each
  # block that the VM writes during the backup in a thin qcow2 image on the NVMe pool, so that the
  # writes of the VM do not wait for its own HDDs. The image lasts only as long as the backup.
  fleecing = {
    enabled = true
    storage = proxmox_storage_directory.nvme_images.id
  }
}
