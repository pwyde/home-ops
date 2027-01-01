# A missing pool stops every plan.
data "truenas_pool" "this" {
  for_each = toset(["hdd-data", "hdd-media", "ssd-data"])

  name = each.key
}
