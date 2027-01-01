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
  # Needs a higher number with each new password, which OpenTofu cannot read back.
  pass_wo_version = 1
}

# Exists on every TrueNAS installation with this ID.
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
