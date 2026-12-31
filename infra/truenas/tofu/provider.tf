# The API key comes from the environment variable TRUENAS_API_KEY. The user name of its owner lets
# the provider prove that it knows the key instead of sending it, which needs TrueNAS 26.0 or later.
# Where TrueNAS does not offer this login, the provider sends the key over the TLS connection.
provider "truenas" {
  endpoint = var.truenas_endpoint
  username = var.truenas_username
}
