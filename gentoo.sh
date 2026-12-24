#!/usr/bin/env bash
# Gentoo, chạy bằng root:  wget -qO- https://raw.githubusercontent.com/cbao76004-creator/monitor-edid/main/gentoo.sh | bash
# Chạy thử (không ghi gì): ... | bash -s -- -n        Ép cổng: ... | CONN=DP-2 bash
set -euo pipefail
die() { echo "LỖI: $*" >&2; exit 1; }

main() {   # bọc trong hàm để tải đứt giữa chừng thì không chạy nửa script
  local base=https://raw.githubusercontent.com/cbao76004-creator/monitor-edid/main
  local conn=${CONN:-} n=() dp=() s dir boot grub=/etc/default/grub
  [[ ${1:-} == -n ]] && n=(-n)
  if (( ! ${#n[@]} )); then
    [[ $EUID -eq 0 ]] || die "cần root"
    grep -qx 'ID=gentoo' /etc/os-release || die "script này chỉ cho Gentoo"
  fi
  if [[ -z $conn ]]; then
    for s in /sys/class/drm/card*-DP-*/status; do
      [[ -e $s && $(<"$s") == connected ]] || continue
      s=${s%/status}; s=${s##*/}; dp+=("${s#card*-}")
    done
    (( ${#dp[@]} == 1 )) || die "thấy ${#dp[@]} cổng DP đang cắm (${dp[*]}); chọn bằng CONN=DP-x"
    conn=${dp[0]}
  fi
  if [[ -f /boot/grub/grub.cfg ]]; then boot=grub
  elif bootctl is-installed >/dev/null 2>&1; then boot=sdboot
  else die "không thấy GRUB hay systemd-boot (/boot đã mount chưa?)"; fi

  dir=$(mktemp -d); cd "$dir"
  wget -q "$base/edid-install.sh" "$base/2k_170hz_fixed.bin"
  echo "Cổng $conn, bootloader $boot. Cổng DP đen hình sau reboot thì dùng HDMI."

  if [[ $boot == grub ]]; then
    if (( ${#n[@]} )); then cp "$grub" grub.test; grub=$dir/grub.test; fi
    grep -q '^GRUB_CMDLINE_LINUX_DEFAULT=' "$grub" || echo 'GRUB_CMDLINE_LINUX_DEFAULT=""' >> "$grub"
  else
    grub=/nonexistent   # để edid-install không đụng GRUB
  fi
  GRUB=$grub bash edid-install.sh "${n[@]}" -y -r 170 2k_170hz_fixed.bin "$conn" monitor_2k.bin

  if [[ $boot == sdboot ]]; then
    local p="drm.edid_firmware=$conn:edid/monitor_2k.bin" f=/etc/kernel/cmdline
    if (( ${#n[@]} )); then echo "+ thêm $p vào $f, emerge --config gentoo-kernel-bin"; return; fi
    mkdir -p /etc/kernel
    # chưa có file thì lấy cmdline đang boot được, để không mất root=
    [[ -s $f ]] || tr ' ' '\n' < /proc/cmdline | grep -vE '^(BOOT_IMAGE|initrd)=' | paste -sd' ' > "$f"
    grep -qF -- "$p" "$f" || sed -i "1s|\$| $p|" "$f"
    emerge --config sys-kernel/gentoo-kernel-bin
  fi
  (( ${#n[@]} )) || echo "XONG. Gõ: reboot"
}
main "$@"
