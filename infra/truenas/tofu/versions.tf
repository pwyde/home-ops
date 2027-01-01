terraform {
  # 1.8 evaluates variables in the encryption block.
  required_version = ">= 1.8.0"

  required_providers {
    truenas = {
      source  = "truenas/truenas"
      version = "~> 1.12.0"
    }
  }

  encryption {
    key_provider "pbkdf2" "state" {
      passphrase = var.state_passphrase
    }

    method "aes_gcm" "state" {
      keys = key_provider.pbkdf2.state
    }

    state {
      method   = method.aes_gcm.state
      enforced = true
    }

    plan {
      method   = method.aes_gcm.state
      enforced = true
    }
  }
}
