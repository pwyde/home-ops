import {
  to = truenas_mail.this
  id = "mail"
}

resource "truenas_mail" "this" {
  fromemail      = var.mail_from_address
  fromname       = var.mail_from_name
  outgoingserver = "smtp.eu.mailgun.org"
  port           = 465
  security       = "SSL"
  smtp           = true
  user           = var.smtp_username
  pass           = var.smtp_password
  # OpenTofu cannot read the password back, so a new password also needs a higher number here.
  pass_wo_version = 1
}

# Every TrueNAS installation has this service with the same ID.
import {
  to = truenas_alert_service.email
  id = "2"
}

resource "truenas_alert_service" "email" {
  name    = "E-Mail"
  level   = "WARNING"
  enabled = true
  attributes = jsonencode({
    type  = "Mail"
    email = var.alert_email
  })
}
