# A raw PCI address needs root@pam, a mapping only the privilege Mapping.Use. The IDs and IOMMU
# groups come from lspci -nn and /sys/bus/pci/devices/<address>/.

resource "proxmox_hardware_mapping_pci" "sas3008" {
  name    = "sas3008"
  comment = "Broadcom / LSI SAS3008 (ServeRAID M1215) of the TrueNAS VM"

  map = [
    {
      node         = var.node_name
      path         = "0000:41:00.0"
      id           = "1000:0097"
      subsystem_id = "1000:30e0"
      iommu_group  = 47
    },
  ]
}

resource "proxmox_hardware_mapping_pci" "fch_sata" {
  name    = "fch-sata"
  comment = "AMD FCH SATA controller in AHCI mode of the TrueNAS VM"

  map = [
    {
      node         = var.node_name
      path         = "0000:4a:00.0"
      id           = "1022:7901"
      subsystem_id = "15d9:7901"
      iommu_group  = 59
    },
  ]
}
