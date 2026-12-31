terraform {
  # 1.8 evaluates variables in the encryption block.
  required_version = ">= 1.8.0"

  required_providers {
    truenas = {
      source  = "truenas/truenas"
      version = "~> 1.12.0"
    }
  }

  # The state can hold secret values of TrueNAS, so it is always encrypted. The passphrase comes
  # from TF_VAR_state_passphrase.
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
