# The UI certificate from Let's Encrypt. TrueNAS solves the DNS challenge through Cloudflare and
# renews the certificate in place, so OpenTofu takes no part in a renewal.
import {
  for_each = var.truenas_restored ? toset(["3"]) : toset([])

  to = truenas_acme_dns_authenticator.cloudflare
  id = each.key
}

resource "truenas_acme_dns_authenticator" "cloudflare" {
  name = "CloudflareDNS"
  attributes = jsonencode({
    authenticator = "cloudflare"
    api_token     = var.cloudflare_api_token
  })
}

import {
  for_each = var.truenas_restored ? toset(["8"]) : toset([])

  to = truenas_certificate.request
  id = each.key
}

resource "truenas_certificate" "request" {
  name        = "CertificateSigningRequest_TrueNAS"
  create_type = "CERTIFICATE_CREATE_CSR"
  key_type    = "RSA"
  key_length  = 4096
  common      = "nas.wyde.network"
  san         = ["nas.wyde.network", "truenas.wyde.network"]

  lifecycle {
    prevent_destroy = true
  }
}

import {
  for_each = var.truenas_restored ? toset(["9"]) : toset([])

  to = truenas_certificate.ui
  id = each.key
}

resource "truenas_certificate" "ui" {
  name               = "LetsEncrypt_TrueNAS"
  create_type        = "CERTIFICATE_CREATE_ACME"
  acme_directory_uri = "https://acme-v02.api.letsencrypt.org/directory"
  csr_id             = truenas_certificate.request.id
  tos                = true
  renew_days         = 10

  dns_mapping = {
    for name in ["nas.wyde.network", "truenas.wyde.network"] :
    "DNS:${name}" => truenas_acme_dns_authenticator.cloudflare.id
  }

  lifecycle {
    prevent_destroy = true
  }
}
