#!/usr/bin/env bash
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Run as root"
  exit 1
fi

BACKUP_DIR="/root/proxmox-fix-backups/$(date +%F-%H%M%S)-gpu"
mkdir -p "$BACKUP_DIR"
cp -a /etc/default/grub "$BACKUP_DIR/" 2>/dev/null || true
cp -a /etc/kernel/cmdline "$BACKUP_DIR/" 2>/dev/null || true
cp -a /etc/modprobe.d "$BACKUP_DIR/" 2>/dev/null || true
cp -a /etc/modules "$BACKUP_DIR/" 2>/dev/null || true

mapfile -t GPUS < <(lspci -Dnn | awk '/VGA compatible controller|3D controller|Display controller/ {print $1}')
if [[ ${#GPUS[@]} -eq 0 ]]; then
  echo "No GPUs detected"
  exit 1
fi

echo "Detected GPUs:"
for i in "${!GPUS[@]}"; do
  bdf="${GPUS[$i]}"
  echo "[$i] $(lspci -Dnn -s "$bdf")"
  audio=$(lspci -Dnn | awk -v gpu="$bdf" 'BEGIN{split(gpu,a,":"); slot=a[1]":"a[2]} $1 ~ "^"slot && /Audio device/ {print $1" "$0}')
  if [[ -n "$audio" ]]; then
    echo "    audio: $audio"
  fi
done

echo
read -rp "Choose the GPU index to KEEP for host/TinyPilot: " HOST_IDX
[[ "$HOST_IDX" =~ ^[0-9]+$ ]] || { echo "Invalid choice"; exit 1; }
[[ "$HOST_IDX" -lt ${#GPUS[@]} ]] || { echo "Out of range"; exit 1; }

VFIO_IDS=()
for i in "${!GPUS[@]}"; do
  [[ "$i" == "$HOST_IDX" ]] && continue
  bdf="${GPUS[$i]}"
  id=$(lspci -nns "$bdf" | sed -n 's/.*\[\([0-9a-f]\{4\}:[0-9a-f]\{4\}\)\].*/\1/p' | head -n1)
  [[ -n "$id" ]] && VFIO_IDS+=("$id")
  while IFS= read -r abdf; do
    aid=$(lspci -nns "$abdf" | sed -n 's/.*\[\([0-9a-f]\{4\}:[0-9a-f]\{4\}\)\].*/\1/p' | head -n1)
    [[ -n "$aid" ]] && VFIO_IDS+=("$aid")
  done < <(lspci -Dnn | awk -v gpu="$bdf" 'BEGIN{split(gpu,a,":"); slot=a[1]":"a[2]} $1 ~ "^"slot && /Audio device/ {print $1}')
done

if [[ ${#VFIO_IDS[@]} -eq 0 ]]; then
  echo "No passthrough GPUs selected"
  exit 0
fi

uniq_ids=$(printf "%s\n" "${VFIO_IDS[@]}" | awk '!seen[$0]++' | paste -sd, -)

grep -qxF vfio /etc/modules || echo vfio >> /etc/modules
grep -qxF vfio_iommu_type1 /etc/modules || echo vfio_iommu_type1 >> /etc/modules
grep -qxF vfio_pci /etc/modules || echo vfio_pci >> /etc/modules
grep -qxF vfio_virqfd /etc/modules || echo vfio_virqfd >> /etc/modules

cat > /etc/modprobe.d/vfio.conf <<EOL
options vfio-pci ids=${uniq_ids} disable_vga=1
options vfio_iommu_type1 allow_unsafe_interrupts=1
softdep nouveau pre: vfio-pci
softdep nvidia pre: vfio-pci
softdep amdgpu pre: vfio-pci
softdep radeon pre: vfio-pci
EOL

if [[ -f /etc/default/grub ]]; then
  if grep -q '^GRUB_CMDLINE_LINUX_DEFAULT=' /etc/default/grub; then
    sed -i 's/^GRUB_CMDLINE_LINUX_DEFAULT="\(.*\)"/GRUB_CMDLINE_LINUX_DEFAULT="\1 intel_iommu=on iommu=pt"/' /etc/default/grub
  fi
  update-grub || true
fi
if [[ -f /etc/kernel/cmdline ]]; then
  grep -q 'intel_iommu=on' /etc/kernel/cmdline || sed -i 's#$# intel_iommu=on iommu=pt#' /etc/kernel/cmdline
  proxmox-boot-tool refresh || true
fi

update-initramfs -u -k all || true

echo
echo "Host GPU kept: $(lspci -Dnn -s "${GPUS[$HOST_IDX]}")"
echo "VFIO IDs: ${uniq_ids}"
echo "Done. Backups: $BACKUP_DIR"
echo "Reboot required."
