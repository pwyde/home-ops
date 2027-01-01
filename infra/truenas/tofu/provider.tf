# The API key comes from TRUENAS_API_KEY. With the user name, the provider proves that it knows the
# key instead of sending it.
provider "truenas" {
  endpoint = var.truenas_endpoint
  username = var.truenas_username
}
