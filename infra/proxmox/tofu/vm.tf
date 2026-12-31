# The TrueNAS VM comes back from a backup, so OpenTofu imports it once truenas_restored is set. A
# backup keeps the VM ID, the MAC addresses and the disks.
import {
  for_each = var.truenas_restored ? toset(["${var.node_name}/${var.truenas_vm_id}"]) : toset([])

  to = proxmox_virtual_environment_vm.truenas[0]
  id = each.value
}

resource "proxmox_virtual_environment_vm" "truenas" {
  count = var.truenas_restored ? 1 : 0

  name      = "truenas"
  node_name = var.node_name
  vm_id     = var.truenas_vm_id
  machine   = "q35"
  bios      = "ovmf"

  # A change that needs a restart fails or waits for the owner, because the provider would otherwise
  # restart the NAS on its own.
  reboot_after_update = false

  # The first VM to start. Any other VM waits one minute.
  on_boot = true
  startup {
    order    = 1
    up_delay = 60
  }

  boot_order    = ["scsi0", "ide2", "net0"]
  scsi_hardware = "virtio-scsi-single"

  operating_system {
    type = "l26"
  }

  agent {
    enabled = true
    trim    = true
  }

  cpu {
    cores = 6
    type  = "host"
  }

  # Without ballooning, because PCI passthrough pins the whole memory of the VM.
  memory {
    dedicated = 65536
  }

  efi_disk {
    datastore_id = proxmox_storage_directory.nvme_images.id
    file_format  = "qcow2"
    type         = "4m"
  }

  # Boot pool. The data pools are on the two disk controllers below.
  disk {
    interface    = "scsi0"
    datastore_id = proxmox_storage_directory.nvme_images.id
    file_format  = "qcow2"
    size         = 20
    discard      = "on"
    iothread     = true
    ssd          = true
  }

  # Empty drive, for the installation image.
  cdrom {
    interface = "ide2"
    file_id   = "none"
  }

  hostpci {
    device  = "hostpci0"
    mapping = proxmox_hardware_mapping_pci.sas3008.name
    pcie    = true
    rombar  = true
  }

  hostpci {
    device  = "hostpci1"
    mapping = proxmox_hardware_mapping_pci.fch_sata.name
    rombar  = false
  }

  network_device {
    bridge      = "vmbr0"
    vlan_id     = 20
    mac_address = var.truenas_mac_address_0
    firewall    = true
  }

  network_device {
    bridge      = "vmbr0"
    vlan_id     = 20
    mac_address = var.truenas_mac_address_1
    firewall    = true
  }

  lifecycle {
    prevent_destroy = true
    # Only root@pam may set rng. The power state belongs to the owner, because the VM must not start
    # before its firewall exists.
    ignore_changes = [rng, started]
  }
}
