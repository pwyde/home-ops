# OpenTofu only reads the pools and never creates, changes or deletes one. A pool that is missing
# stops every plan.
data "truenas_pool" "this" {
  for_each = toset(["hdd-data", "hdd-media", "ssd-data"])

  name = each.key
}
