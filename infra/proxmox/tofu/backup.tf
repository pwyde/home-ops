# Unlike the web UI, the API compresses nothing and writes no notes by default.
locals {
  backup_defaults = {
    vmid              = [tostring(var.truenas_vm_id)]
    mode              = "snapshot"
    compress          = "zstd"
    notes_template    = "{{guestname}}"
    notification_mode = "notification-system"
  }
}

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

  # The target is as fast as the source, so fleecing would gain nothing.
  fleecing = {
    enabled = false
  }
}

# Survives the loss of the NVMe pool, unlike the daily backup.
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

  # Without fleecing, the writes of the VM would wait for its own HDDs, which hold the target.
  fleecing = {
    enabled = true
    storage = proxmox_storage_directory.nvme_images.id
  }
}
