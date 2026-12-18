#!/usr/bin/env bash
# Run on the physical Linux computer to create the Ubuntu desktop host VM.
set -euo pipefail

VM_NAME="iot-host"
RELEASE_URL="https://releases.ubuntu.com/24.04"
DEFAULT_VM_DIR="$HOME/iot-desktop-vm"
LARGE_VOLUME="/goinfre/$(id -un)"
if [[ -d "$LARGE_VOLUME" && -w "$LARGE_VOLUME" ]]; then
  DEFAULT_VM_DIR="$LARGE_VOLUME/iot-desktop-vm"
fi
VM_DIR="${IOT_VM_DIR:-$DEFAULT_VM_DIR}"

if [[ $(uname -m) != x86_64 ]]; then
  printf 'This VM setup requires an x86-64 physical computer.\n' >&2
  exit 1
fi

for command in VBoxManage curl sha256sum flock; do
  if ! command -v "$command" >/dev/null; then
    printf 'Install %s on the physical computer and run this script again.\n' "$command" >&2
    exit 1
  fi
done

mkdir -p -- "$VM_DIR"
VM_DIR=$(cd -- "$VM_DIR" && pwd -P)
exec 9>"$VM_DIR/.setup.lock"
if ! flock -n 9; then
  printf 'Another setup is using %s.\n' "$VM_DIR" >&2
  exit 1
fi

# VirtualBox can start a background service that outlives this script.
vbox() {
  VBoxManage "$@" 9>&-
}

if ! vbox list vms >/dev/null; then
  printf 'VirtualBox could not contact its background service. Get VBoxManage list vms working before retrying.\n' >&2
  exit 1
fi

if vbox showvminfo "$VM_NAME" --machinereadable >/dev/null 2>&1; then
  printf 'VirtualBox already has a VM named %s. Open it from VirtualBox Manager.\n' "$VM_NAME"
  exit 0
fi

if [[ -e "$VM_DIR/$VM_NAME" || -L "$VM_DIR/$VM_NAME" ]]; then
  printf 'Found an existing VM directory at %s. Use IOT_VM_DIR to select a new location.\n' "$VM_DIR/$VM_NAME" >&2
  exit 1
fi

# The Ubuntu release directory can list more than one desktop point release.
ISO_ENTRY=$(curl -fsSL --retry 3 "$RELEASE_URL/SHA256SUMS" | awk '
  $2 ~ /^\*?ubuntu-24\.04(\.[0-9]+)*-desktop-amd64\.iso$/ &&
    length($1) == 64 && $1 !~ /[^[:xdigit:]]/ {
    sub(/^\*/, "", $2)
    print $1, $2
  }
' | sort -k2,2V | tail -n 1)
if [[ -z "$ISO_ENTRY" ]]; then
  printf 'Ubuntu did not list a 24.04 Desktop AMD64 ISO in its checksum manifest.\n' >&2
  exit 1
fi
read -r ISO_SHA ISO_NAME <<< "$ISO_ENTRY"
ISO_PATH="$VM_DIR/$ISO_NAME"
PARTIAL_ISO="$ISO_PATH.part"

iso_matches_checksum() {
  printf '%s *%s\n' "$ISO_SHA" "$1" | sha256sum --check --status
}

check_download_space() {
  local iso_size partial_size=0 remaining available
  iso_size=$(curl -fsSIL --max-time 15 "$RELEASE_URL/$ISO_NAME" | awk '
    /^HTTP\// { size = "" }
    tolower($1) == "content-length:" { size = $2; sub(/\r$/, "", size) }
    END { print size }
  ') || return 0
  if [[ ! "$iso_size" =~ ^[0-9]+$ ]]; then
    return 0
  fi
  if [[ -f "$PARTIAL_ISO" ]]; then
    partial_size=$(stat -c %s -- "$PARTIAL_ISO")
  fi
  remaining=$((iso_size - partial_size))
  available=$(df -B1 --output=avail -- "$VM_DIR" | awk 'NR == 2 { print $1 }')
  if (( remaining > available )); then
    printf 'The remaining ISO download needs %s MiB. Only %s MiB is free in %s.\n' \
      "$(((remaining + 1048575) / 1048576))" "$((available / 1048576))" "$VM_DIR" >&2
    printf 'Set IOT_VM_DIR to a directory on a larger filesystem and retry.\n' >&2
    exit 1
  fi
}

if [[ -f "$ISO_PATH" ]]; then
  if ! iso_matches_checksum "$ISO_PATH"; then
    printf 'The cached ISO failed verification. Move %s aside and run this script again.\n' "$ISO_PATH" >&2
    exit 1
  fi
else
  if [[ ! -f "$PARTIAL_ISO" ]] || ! iso_matches_checksum "$PARTIAL_ISO"; then
    check_download_space
    printf 'Downloading %s\n' "$ISO_NAME"
    if ! curl -fL --retry 3 --continue-at - --output "$PARTIAL_ISO" "$RELEASE_URL/$ISO_NAME"; then
      printf 'The download stopped. Retry in the same directory to resume from %s.\n' "$PARTIAL_ISO" >&2
      printf 'If the destination is full, move the partial ISO to a larger directory and set IOT_VM_DIR to that path.\n' >&2
      exit 1
    fi
    if ! iso_matches_checksum "$PARTIAL_ISO"; then
      printf 'The download failed verification. Removing the invalid partial ISO.\n' >&2
      rm -- "$PARTIAL_ISO"
      exit 1
    fi
  fi
  mv -- "$PARTIAL_ISO" "$ISO_PATH"
fi
printf 'Verified %s\n' "$ISO_PATH"

DISK_PATH="$VM_DIR/$VM_NAME/ubuntu.vdi"
vbox createvm --name "$VM_NAME" --platform-architecture x86 --ostype Ubuntu_64 \
  --basefolder "$VM_DIR" --register

rollback_new_vm() {
  vbox unregistervm "$VM_NAME" --delete >/dev/null || return
  if [[ -f "$DISK_PATH" ]]; then
    vbox closemedium disk "$DISK_PATH" --delete >/dev/null || true
  fi
}
trap rollback_new_vm EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

vbox modifyvm "$VM_NAME" --cpus 4 --memory 5120 --nested-hw-virt on \
  --ioapic on --graphicscontroller vmsvga --vram 128 --nic1 nat \
  --boot1 dvd --boot2 disk --boot3 none --boot4 none
vbox storagectl "$VM_NAME" --name SATA --add sata --controller IntelAhci --portcount 2
vbox createmedium disk --filename "$DISK_PATH" --size 51200 --format VDI --variant Standard
vbox storageattach "$VM_NAME" --storagectl SATA --port 0 --device 0 --type hdd \
  --medium "$DISK_PATH"
vbox storageattach "$VM_NAME" --storagectl SATA --port 1 --device 0 --type dvddrive \
  --medium "$ISO_PATH"

trap - EXIT INT TERM
printf 'Start the Ubuntu installer with: VBoxManage startvm "%s" --type gui\n' "$VM_NAME"
