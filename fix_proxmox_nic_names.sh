#!/usr/bin/env bash
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Run as root"
  exit 1
fi

BACKUP_DIR="/root/proxmox-fix-backups/$(date +%F-%H%M%S)-nic"
mkdir -p "$BACKUP_DIR"
cp -a /etc/network "$BACKUP_DIR/" 2>/dev/null || true
cp -a /etc/systemd/network "$BACKUP_DIR/" 2>/dev/null || true
cp -a /etc/default/grub "$BACKUP_DIR/" 2>/dev/null || true
cp -a /etc/kernel/cmdline "$BACKUP_DIR/" 2>/dev/null || true

mapfile -t ETHS < <(ls /sys/class/net | grep -E '^(en|eth)' | sort)
if [[ ${#ETHS[@]} -eq 0 ]]; then
  echo "No ethernet interfaces found"
  exit 1
fi

echo "Detected interfaces:"
for i in "${!ETHS[@]}"; do
  iface="${ETHS[$i]}"
  mac=$(cat "/sys/class/net/$iface/address")
  state=$(cat "/sys/class/net/$iface/operstate" 2>/dev/null || echo unknown)
  echo "  [$i] $iface  MAC=$mac  state=$state"
done

echo
read -rp "Choose the management interface index: " MGMT_IDX
[[ "$MGMT_IDX" =~ ^[0-9]+$ ]] || { echo "Invalid choice"; exit 1; }
[[ "$MGMT_IDX" -lt ${#ETHS[@]} ]] || { echo "Out of range"; exit 1; }

mkdir -p /etc/systemd/network
rm -f /etc/systemd/network/1*-persistent-net.link /etc/systemd/network/*-mgmt*.link /etc/systemd/network/*-lan*.link

count=0
for iface in "${ETHS[@]}"; do
  mac=$(cat "/sys/class/net/$iface/address")
  if [[ "$iface" == "${ETHS[$MGMT_IDX]}" ]]; then
    newname="lan0"
  else
    ((count+=1))
    newname="lan${count}"
  fi
  cat > "/etc/systemd/network/$((10+count))-persistent-${newname}.link" <<EOL
[Match]
MACAddress=${mac}

[Link]
Name=${newname}
EOL
  echo "Mapped $iface ($mac) -> $newname"
done

read -rp "Management IP/CIDR [192.168.8.129/24]: " MGMT_IP
MGMT_IP=${MGMT_IP:-192.168.8.129/24}
read -rp "Gateway [192.168.8.1]: " GATEWAY
GATEWAY=${GATEWAY:-192.168.8.1}

cat > /etc/network/interfaces <<EOL
auto lo
iface lo inet loopback

iface lan0 inet manual
EOL

for n in $(seq 1 $count); do
  echo "iface lan$n inet manual" >> /etc/network/interfaces
 done

cat >> /etc/network/interfaces <<EOL

auto vmbr0
iface vmbr0 inet static
    address ${MGMT_IP}
    gateway ${GATEWAY}
    bridge-ports lan0
    bridge-stp off
    bridge-fd 0

source /etc/network/interfaces.d/*
EOL

if [[ -f /etc/default/grub ]]; then
  sed -i -E 's/(^GRUB_CMDLINE_LINUX(_DEFAULT)?=.*)net.ifnames=0 ?/\1/g' /etc/default/grub || true
  sed -i -E 's/(^GRUB_CMDLINE_LINUX(_DEFAULT)?=.*)biosdevname=0 ?/\1/g' /etc/default/grub || true
  update-grub || true
fi

if [[ -f /etc/kernel/cmdline ]]; then
  sed -i 's/ net.ifnames=0//g; s/ biosdevname=0//g' /etc/kernel/cmdline || true
  proxmox-boot-tool refresh || true
fi

update-initramfs -u -k all || true

echo
echo "Done. Backups: $BACKUP_DIR"
echo "Reboot required."
