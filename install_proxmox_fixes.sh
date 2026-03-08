#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
echo "Choose what to apply:"
echo "  1) Network naming / vmbr0 fix only"
echo "  2) GPU passthrough setup only"
echo "  3) Both"
read -rp "Selection [1-3]: " sel
case "$sel" in
  1) ./fix_proxmox_nic_names.sh ;;
  2) ./setup_proxmox_gpu_passthrough.sh ;;
  3) ./fix_proxmox_nic_names.sh; echo; ./setup_proxmox_gpu_passthrough.sh ;;
  *) echo "Invalid selection"; exit 1 ;;
esac
