# The API key comes from the environment variable TRUENAS_API_KEY. With the user name of its owner,
# the provider proves that it knows the key and never sends it.
provider "truenas" {
  endpoint = var.truenas_endpoint
  username = var.truenas_username
}
