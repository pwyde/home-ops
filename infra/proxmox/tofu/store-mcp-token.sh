#!/usr/bin/env bash
#
# Stores the new API token of proxmox-mcp@pve in the 1Password item that the Proxmox VE MCP server
# reads. The token comes from the OpenTofu state and reaches op as JSON on stdin, so that it never
# appears on screen or on a command line.
#
# Runs in the folder tofu/ after the first apply, with the passphrase of the state from 1Password:
#   op run --env-file=tofu.env -- ./store-mcp-token.sh
#
# Environment:
#   MCP_VAULT  Vault of the item, default Kubernetes.
#   MCP_ITEM   Title of the item, default proxmox-mcp.
#   MCP_FIELD  Label of the field with the secret of the token, default PROXMOX_MCP_API_KEY.

set -euo pipefail

readonly VAULT="${MCP_VAULT:-Kubernetes}"
readonly ITEM="${MCP_ITEM:-proxmox-mcp}"
readonly FIELD="${MCP_FIELD:-PROXMOX_MCP_API_KEY}"

err() {
  echo "[$(date +'%Y-%m-%dT%H:%M:%S%z')] $*" >&2
}

check_tools() {
  local tool
  local missing=0
  for tool in tofu op jq; do
    if ! command -v "${tool}" > /dev/null 2>&1; then
      err "Missing command: ${tool}"
      missing=1
    fi
  done
  if ((missing)); then
    exit 1
  fi
}

#######################################
# Copies the secret of the token from the OpenTofu state into one field of the 1Password item.
# Globals:
#   VAULT
#   ITEM
#   FIELD
# Outputs:
#   Writes the token ID, the field, the item and the vault to stdout.
#######################################
main() {
  local token_id
  local token
  local secret
  local item
  local updated

  check_tools
  token_id="$(tofu output -raw proxmox_mcp_token_id)"
  token="$(tofu output -raw proxmox_mcp_token_value)"
  # The provider returns <token ID>=<secret>, and the MCP server takes the secret alone, because
  # its settings name the account and the token.
  if [[ -z "${token_id}" || "${token}" != "${token_id}="?* ]]; then
    err "The state holds no token value of the form ${token_id}=<secret>."
    exit 1
  fi
  secret="${token#"${token_id}="}"
  unset token

  # The item goes through jq unchanged apart from the one field, and jq reads the secret from the
  # environment. op returns hidden fields with their values only with --reveal; an empty hidden
  # field of the item's own, such as PROXMOX_MCP_TOKEN, would be written back empty, so jq stops
  # instead. Built-in fields, which have a purpose, may be empty. op item edit runs only after jq
  # has succeeded, because it replaces the whole item with its input.
  item="$(op item get "${ITEM}" --vault "${VAULT}" --format json --reveal)"
  updated="$(printf '%s\n' "${item}" | MCP_SECRET="${secret}" jq --arg field "${FIELD}" '
    if ([.fields[] | select(.label == $field)] | length) != 1 then
      error("The item needs exactly one field \($field).")
    elif any(.fields[]; .type == "CONCEALED" and .label != $field and (has("purpose") | not)
             and ((.value // "") == "")) then
      error("A hidden field of the item came back without its value.")
    else
      .fields |= map(if .label == $field then .value = env.MCP_SECRET else . end)
    end')"
  unset item secret
  printf '%s\n' "${updated}" | op item edit "${ITEM}" --vault "${VAULT}" > /dev/null
  unset updated
  echo "Stored the token ${token_id} in the field ${FIELD} of ${ITEM} in the vault ${VAULT}."
}

main "$@"
