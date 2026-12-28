#!/usr/bin/env bash
#
# Builds the ISO for the automated installation of Proxmox VE.
#
# Runs on a Debian or Proxmox VE system with the packages proxmox-auto-install-assistant and
# xorriso. Downloads and verifies the official ISO, renders answer.toml from answer.toml.in and
# embeds it in a new ISO. The e-mail address of root and the MAC addresses of the bond come from
# the local.yaml of the playbooks. The rendered answer.toml is deleted on exit, because it holds the
# password hash of root.
#
# Usage: build-iso.sh <ssh-public-key-file> <local.yaml>
#
# The password of root comes as one line on stdin, such as from op read on the workstation:
#   op read op://<vault>/<item>/password | ssh <host> ./iso/build-iso.sh <key file> local.yaml
# In a terminal, the script asks for it twice instead.
#
# Environment:
#   PVE_ISO_VERSION  Release of the ISO, default 9.3-1.
#   OUTPUT_DIR       Directory for the downloads and the new ISO, default the current directory.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
readonly ISO_VERSION="${PVE_ISO_VERSION:-9.3-1}"
# An absolute path, because the functions below change into it more than once.
OUTPUT_DIR="$(cd -- "${OUTPUT_DIR:-${PWD}}" && pwd)"
readonly OUTPUT_DIR
readonly ISO_BASE_URL="https://enterprise.proxmox.com/iso"
readonly ISO_NAME="proxmox-ve_${ISO_VERSION}.iso"
readonly AUTO_ISO_NAME="proxmox-ve_${ISO_VERSION}-auto-pve.iso"
# The disk filter of the answer file and the check of check_disk_filter.
readonly DISK_MODEL="Samsung SSD 980 PRO 1TB"
export DISK_MODEL

# render_answer_file sets ANSWER_FILE, and read_settings sets the values that it renders.
ANSWER_FILE=""
MAILTO=""
BOND_MAC_1=""
BOND_MAC_2=""
ROOT_SSH_KEY=""
ROOT_PASSWORD_HASH=""

err() {
  echo "[$(date +'%Y-%m-%dT%H:%M:%S%z')] $*" >&2
}

cleanup() {
  if [[ -n "${ANSWER_FILE}" && -f "${ANSWER_FILE}" ]]; then
    rm -f -- "${ANSWER_FILE}"
  fi
}

check_tools() {
  local tool
  local missing=0
  for tool in proxmox-auto-install-assistant xorriso curl sha256sum openssl awk yq; do
    if ! command -v "${tool}" > /dev/null 2>&1; then
      err "Missing command: ${tool}"
      missing=1
    fi
  done
  if ((missing)); then
    err "Install them with: apt install proxmox-auto-install-assistant xorriso curl openssl yq"
    exit 1
  fi
}

#######################################
# Downloads the official ISO once and verifies it against SHA256SUMS on every run.
# Globals:
#   OUTPUT_DIR
#   ISO_BASE_URL
#   ISO_NAME
# Outputs:
#   Writes the ISO and SHA256SUMS to OUTPUT_DIR.
#######################################
download_iso() {
  cd "${OUTPUT_DIR}"
  # The download goes to a temporary name, so that an interrupted one is not taken for the ISO on
  # the next run.
  if [[ ! -f "${ISO_NAME}" ]]; then
    curl --fail --location --output "${ISO_NAME}.part" "${ISO_BASE_URL}/${ISO_NAME}"
    mv -- "${ISO_NAME}.part" "${ISO_NAME}"
  fi
  curl --fail --silent --show-error --location --output SHA256SUMS "${ISO_BASE_URL}/SHA256SUMS"
  if ! awk -v name="${ISO_NAME}" '$2 == name' SHA256SUMS | sha256sum --check --strict -; then
    err "The checksum of ${ISO_NAME} does not match SHA256SUMS."
    exit 1
  fi
}

#######################################
# Lists the disks that the disk filter of answer.toml.in selects. Only the host itself shows the two
# NVMe SSDs.
# Globals:
#   DISK_MODEL
# Outputs:
#   Writes the matching disks to stdout.
#######################################
check_disk_filter() {
  echo "Disks that match ID_MODEL='${DISK_MODEL}' on this system:"
  proxmox-auto-install-assistant device-match disk ID_MODEL="${DISK_MODEL}" || true
}

#######################################
# Prints one value of local.yaml. The expression works with both yq of Debian, a wrapper of jq, and
# yq of Mike Farah.
# Arguments:
#   The path of local.yaml.
#   The yq path of the value, such as .pve_root_email.
# Outputs:
#   Writes the value to stdout, or nothing when the key is missing.
#######################################
read_local_value() {
  yq -r "$2 // \"\"" "$1"
}

#######################################
# Reads the SSH key, the values of local.yaml and the password of root, and exports them for awk in
# render_answer_file.
# Globals:
#   MAILTO
#   BOND_MAC_1
#   BOND_MAC_2
#   ROOT_SSH_KEY
#   ROOT_PASSWORD_HASH
# Arguments:
#   The path of the SSH public key file.
#   The path of local.yaml.
# Returns:
#   Exits with 1 when a value is missing or invalid.
#######################################
read_settings() {
  local key_file="$1"
  local local_file="$2"
  local mac
  local password
  local password_check

  if [[ ! -f "${key_file}" ]]; then
    err "SSH public key file not found: ${key_file}"
    exit 1
  fi
  ROOT_SSH_KEY="$(head -n 1 -- "${key_file}")"
  if [[ "${ROOT_SSH_KEY}" != ssh-* ]]; then
    err "${key_file} does not look like an OpenSSH public key."
    exit 1
  fi

  if [[ ! -f "${local_file}" ]]; then
    err "local.yaml not found: ${local_file}"
    exit 1
  fi
  MAILTO="$(read_local_value "${local_file}" .pve_root_email)"
  if [[ -z "${MAILTO}" ]]; then
    err "pve_root_email is missing in ${local_file}."
    exit 1
  fi
  BOND_MAC_1="$(read_local_value "${local_file}" '.bond_mac_addresses[0]')"
  BOND_MAC_2="$(read_local_value "${local_file}" '.bond_mac_addresses[1]')"
  for mac in "${BOND_MAC_1}" "${BOND_MAC_2}"; do
    if [[ ! "${mac}" =~ ^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$ ]]; then
      err "bond_mac_addresses in ${local_file} needs two MAC addresses, not '${mac}'."
      exit 1
    fi
  done

  # IFS= keeps spaces at the start and the end of the password. A password on stdin needs no
  # confirmation, and || true keeps a last line without a newline for the check below.
  if [[ -t 0 ]]; then
    IFS= read -r -s -p "Password of root: " password
    echo
    IFS= read -r -s -p "Password of root, again: " password_check
    echo
  else
    IFS= read -r password || true
    password_check="${password}"
  fi
  if [[ -z "${password}" || "${password}" != "${password_check}" ]]; then
    err "The passwords are empty or do not match."
    exit 1
  fi
  ROOT_PASSWORD_HASH="$(printf '%s\n' "${password}" | openssl passwd -6 -stdin)"
  unset password password_check
  export MAILTO BOND_MAC_1 BOND_MAC_2 ROOT_SSH_KEY ROOT_PASSWORD_HASH
}

#######################################
# Renders answer.toml.in into a temporary file that only the owner can read, and validates it.
# Globals:
#   ANSWER_FILE
#   DISK_MODEL
#   SCRIPT_DIR
# Outputs:
#   Writes the result of the validation to stdout.
# Returns:
#   Exits with 1 when a placeholder is left.
#######################################
render_answer_file() {
  ANSWER_FILE="$(mktemp --tmpdir answer.XXXXXX.toml)"
  chmod 600 "${ANSWER_FILE}"
  # awk takes the values from the environment and inserts them literally, so that characters such
  # as $, / and & in the values need no escaping.
  awk '
    function replace(line, token, value,    pos) {
      while ((pos = index(line, token)) > 0) {
        line = substr(line, 1, pos - 1) value substr(line, pos + length(token))
      }
      return line
    }
    {
      line = replace($0, "@MAILTO@", ENVIRON["MAILTO"])
      line = replace(line, "@BOND_MAC_1@", ENVIRON["BOND_MAC_1"])
      line = replace(line, "@BOND_MAC_2@", ENVIRON["BOND_MAC_2"])
      line = replace(line, "@ROOT_SSH_KEY@", ENVIRON["ROOT_SSH_KEY"])
      line = replace(line, "@ROOT_PASSWORD_HASH@", ENVIRON["ROOT_PASSWORD_HASH"])
      line = replace(line, "@DISK_MODEL@", ENVIRON["DISK_MODEL"])
      print line
    }' "${SCRIPT_DIR}/answer.toml.in" > "${ANSWER_FILE}"
  if grep -E -q '@[A-Z0-9_]+@' "${ANSWER_FILE}"; then
    err "The answer file still contains placeholders."
    exit 1
  fi
  proxmox-auto-install-assistant validate-answer "${ANSWER_FILE}"
}

#######################################
# Embeds the answer file in a copy of the official ISO.
# Globals:
#   OUTPUT_DIR
#   ISO_NAME
#   AUTO_ISO_NAME
#   ANSWER_FILE
# Outputs:
#   Writes the new ISO to OUTPUT_DIR, and its contents and checksum to stdout.
#######################################
prepare_iso() {
  cd "${OUTPUT_DIR}"
  rm -f -- "${AUTO_ISO_NAME}"
  proxmox-auto-install-assistant prepare-iso "${ISO_NAME}" \
    --fetch-from iso \
    --answer-file "${ANSWER_FILE}" \
    --output "${AUTO_ISO_NAME}"
  # The ISO holds the password hash of root, as the answer file does.
  chmod 600 -- "${AUTO_ISO_NAME}"
  proxmox-auto-install-assistant inspect-iso "${AUTO_ISO_NAME}"
  sha256sum "${AUTO_ISO_NAME}"
}

main() {
  if (($# != 2)); then
    err "Usage: $(basename "$0") <ssh-public-key-file> <local.yaml>"
    exit 2
  fi
  trap cleanup EXIT
  check_tools
  read_settings "$1" "$2"
  download_iso
  check_disk_filter
  render_answer_file
  prepare_iso
  echo "Done: ${OUTPUT_DIR}/${AUTO_ISO_NAME}"
}

main "$@"
