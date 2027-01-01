locals {
  # Daily, weekly on Sunday and monthly on the first day, each at midnight.
  snapshot_schedules = {
    daily   = { dom = "*", dow = "*" }
    weekly  = { dom = "*", dow = "0" }
    monthly = { dom = "1", dow = "*" }
  }

  snapshot_tasks = {
    "hdd-data/Backups"   = { id = 2, schedule = "monthly", keep = 6, unit = "MONTH" }
    "hdd-data/Games"     = { id = 3, schedule = "monthly", keep = 3, unit = "MONTH" }
    "hdd-data/Home"      = { id = 4, schedule = "daily", keep = 1, unit = "MONTH" }
    "hdd-data/Photos"    = { id = 5, schedule = "daily", keep = 1, unit = "MONTH" }
    "hdd-data/ProxmoxVE" = { id = 6, schedule = "monthly", keep = 3, unit = "MONTH" }
    "hdd-data/Shared"    = { id = 7, schedule = "weekly", keep = 6, unit = "MONTH" }
    "hdd-media/Media"    = { id = 8, schedule = "weekly", keep = 2, unit = "WEEK" }
  }

  scrub_tasks = {
    "hdd-data"  = { id = 3 }
    "hdd-media" = { id = 2 }
    "ssd-data"  = { id = 5 }
  }

  # TrueNAS has no setting for S.M.A.R.T. tests anymore, so cron jobs start them.
  smart_tests = {
    short = { id = 1, type = "SHORT", dom = "5,12,19,26", description = "S.M.A.R.T. Test Short" }
    long  = { id = 2, type = "LONG", dom = "8,22", description = "S.M.A.R.T. Test Long" }
  }
}

import {
  for_each = var.truenas_restored ? local.snapshot_tasks : {}

  to = truenas_periodic_snapshot_task.this[each.key]
  id = tostring(each.value.id)
}

resource "truenas_periodic_snapshot_task" "this" {
  for_each = local.snapshot_tasks

  dataset        = each.key
  naming_schema  = "auto-%Y-%m-%d_%H-%M"
  lifetime_value = each.value.keep
  lifetime_unit  = each.value.unit
  recursive      = false
  allow_empty    = true
  enabled        = true

  schedule = {
    minute = "0"
    hour   = "0"
    dom    = local.snapshot_schedules[each.value.schedule].dom
    month  = "*"
    dow    = local.snapshot_schedules[each.value.schedule].dow
  }
}

import {
  for_each = var.truenas_restored ? local.scrub_tasks : {}

  to = truenas_scrub_task.this[each.key]
  id = tostring(each.value.id)
}

resource "truenas_scrub_task" "this" {
  for_each = local.scrub_tasks

  pool = data.truenas_pool.this[each.key].id
  # Skips a scrub when the last one is less than 10 days old.
  threshold = 10
  enabled   = true

  schedule = {
    minute = "00"
    hour   = "02"
    dom    = "1,15"
    month  = "*"
    dow    = "*"
  }
}

import {
  for_each = var.truenas_restored ? local.smart_tests : {}

  to = truenas_cronjob.smart_test[each.key]
  id = tostring(each.value.id)
}

resource "truenas_cronjob" "smart_test" {
  for_each = local.smart_tests

  description = "S.M.A.R.T. Test: ${each.value.description}"
  command     = "midclt call disk.smart_test ${each.value.type} '${var.smart_test_disks}'"
  user        = "root"
  enabled     = true
  # true discards the output instead of sending it by e-mail.
  stdout = true
  stderr = true

  schedule = {
    minute = "00"
    hour   = "2"
    dom    = each.value.dom
    month  = "*"
    dow    = "*"
  }
}
