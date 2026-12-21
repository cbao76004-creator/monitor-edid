#!/usr/bin/env bash
# edid-install.sh - nạp EDID (dữ liệu màn hình tự khai báo) tuỳ chỉnh cho 1 cổng màn hình lúc boot.
# Dùng:  ./edid-install.sh [-n] [-y] [-f] [-r HZ] FILE.bin CONNECTOR [TÊN_FILE]
#   -n  chạy thử: chỉ in lệnh, không ghi gì
#   -y  không hỏi xác nhận
#   -f  thêm video=CONNECTOR:e (ép cổng luôn "connected"); Nobara dùng theo Bước B, Arch của mày không cần
#   -r  từ chối nếu tần số quét tối đa trong EDID < HZ (chặn nạp nhầm EDID xuất từ HDMI, chỉ tới 144Hz)
# Ví dụ: ./edid-install.sh -r 170 2k_170hz_fixed.bin DP-2 ag2717.bin
set -euo pipefail

DRY=0 YES=0 FORCE=0 HZ=0
ARGS=("$@")
while getopts nyfr: o; do
  case $o in n) DRY=1;; y) YES=1;; f) FORCE=1;; r) HZ=$OPTARG;; *) exit 2;; esac
done
shift $((OPTIND - 1))
SRC=${1:?thiếu FILE.bin}; CONN=${2:?thiếu CONNECTOR, vd DP-2}; NAME=${3:-$(basename "$SRC")}

# tên này đi thẳng vào dòng lệnh kernel, nên chỉ cho ký tự an toàn (dấu phẩy/khoảng trắng sẽ làm hỏng tham số)
[[ $NAME =~ ^[A-Za-z0-9._-]+$ && $CONN =~ ^[A-Za-z0-9-]+$ && $HZ =~ ^[0-9]+$ ]] \
  || { echo "NAME/CONNECTOR chỉ gồm chữ, số, . _ - ; -r phải là số"; exit 2; }
[[ -r $SRC ]] || { echo "không đọc được $SRC"; exit 1; }
(( DRY )) || [[ $EUID -eq 0 ]] || exec sudo bash "$0" "${ARGS[@]}"

DEST=/usr/lib/firmware/edid/$NAME
CMDLINE=${CMDLINE:-/proc/cmdline}   # chỉ đổi khi test
PARAM="drm.edid_firmware=$CONN:edid/$NAME"
run() { if (( DRY )); then echo "+ $*"; else "$@"; fi; }
has() { tr ' ' '\n' < "$CMDLINE" | grep -qxF -- "$1"; }

# shortcut: chỉ hiểu 1 connector trong drm.edid_firmware (không có dạng DP-1:a.bin,DP-2:b.bin), thêm khi cần nhiều màn
OLD=$(tr ' ' '\n' < "$CMDLINE" | grep -F 'drm.edid_firmware=' || true)
if [[ -n $OLD && $OLD != "$PARAM" ]]; then
  echo "cmdline đang chạy đã có '$OLD', khác '$PARAM'. Dùng đúng tên file đó (tham số thứ 3) hoặc gỡ tham số cũ trước."
  exit 1
fi

TMP=$(mktemp); trap 'rm -f "$TMP"' EXIT
echo "EDID: $SRC"
python3 -I - "$SRC" "$TMP" "$HZ" <<'PY'
import sys, hashlib
src, dst, hz = sys.argv[1], sys.argv[2], int(sys.argv[3])
d = bytearray(open(src, "rb").read())
if not d or len(d) % 128 or d[:8] != bytes([0, 255, 255, 255, 255, 255, 255, 0]):
    sys.exit("không phải EDID hợp lệ (sai header hoặc kích thước không chia hết 128)")
for i in range(0, len(d), 128):
    if i and d[i] == 0x70 and 5 + d[i + 2] < 127:    # DisplayID: section có checksum riêng, phủ byte 1..5+size
        k = i + 5 + d[i + 2]
        d[k] = (d[k] - sum(d[i + 1:k + 1])) % 256
    old = d[i + 127]
    d[i + 127] = (old - sum(d[i:i + 128])) % 256      # tổng 128 byte của block phải chia hết 256
    if old != d[i + 127]:
        print(f"  sửa checksum block {i // 128}: {old:#04x} -> {d[i + 127]:#04x}")
assert all(sum(d[i:i + 128]) % 256 == 0 for i in range(0, len(d), 128))
vmax = 0
for o in (0x36, 0x48, 0x5A, 0x6C):
    x = d[o:o + 18]
    if x[:3] == b"\0\0\0" and x[3] == 0xFD:
        vmax = x[6]  # shortcut: bỏ qua offset +255Hz của EDID 1.4, đủ cho màn <= 255Hz
        print(f"  tần số quét {x[5]}-{vmax} Hz, pixel clock tối đa {x[9] * 10} MHz")
    elif x[:3] == b"\0\0\0" and x[3] == 0xFC:
        print("  màn hình:", bytes(x[5:18]).split(b"\0")[0].split(b"\n")[0].decode("ascii", "replace").strip())
if hz > vmax:
    sys.exit(f"EDID chỉ khai tối đa {vmax}Hz < {hz}Hz: file thiếu mode cần dùng (xuất từ HDMI?). Xuất lại bằng CRU khi cắm cáp DP.")
open(dst, "wb").write(d)
print(f"  {len(d)} byte, sha256 {hashlib.sha256(d).hexdigest()[:16]}...")
PY

if (( ! DRY && ! YES )); then
  printf '\033[1;31mCẢNH BÁO RỦI RO:\033[0m sắp ghi %s, sửa kernel parameter (tham số kernel) và rebuild initramfs (ảnh khởi động).\nEDID hỏng thì cổng %s có thể đen hình lúc boot; khôi phục bằng HDMI hoặc TTY (Ctrl+Alt+F3).\n' "$DEST" "$CONN"
  read -rp "Tiếp tục? [y/N] " a
  [[ $a == [yY] ]] || exit 1
fi

# 1. file EDID (backup bản cũ nếu nội dung khác)
if [[ -e $DEST ]] && ! cmp -s "$TMP" "$DEST"; then run cp -a "$DEST" "$DEST.bak"; fi
run install -D -m 644 "$TMP" "$DEST"

# 2. kernel parameter: chỉ thêm cái cmdline đang chạy chưa có
ADD=()
has "$PARAM" || ADD+=("$PARAM")
if (( FORCE )) && ! has "video=$CONN:e"; then ADD+=("video=$CONN:e"); fi
if (( ${#ADD[@]} )); then
  GRUB=${GRUB:-/etc/default/grub}   # chỉ đổi khi test
  if command -v grubby >/dev/null; then                       # Fedora/Nobara
    run grubby --update-kernel=ALL --args="${ADD[*]}"
  elif command -v grub-mkconfig >/dev/null && [[ -f $GRUB ]]; then   # Arch/CachyOS + GRUB
    NEW=(); for p in "${ADD[@]}"; do grep -qF -- "$p" "$GRUB" || NEW+=("$p"); done
    if (( ${#NEW[@]} )); then
      grep -q '^GRUB_CMDLINE_LINUX_DEFAULT="' "$GRUB" \
        || { echo "Không thấy dòng GRUB_CMDLINE_LINUX_DEFAULT=\"...\" trong $GRUB. Tự thêm vào đó: ${NEW[*]}"; exit 1; }
      run cp -a "$GRUB" "$GRUB.bak"
      run sed -i "s|^\(GRUB_CMDLINE_LINUX_DEFAULT=\"[^\"]*\)\"|\1 ${NEW[*]}\"|" "$GRUB"
      (( DRY )) || grep -qF -- "${NEW[0]}" "$GRUB" \
        || { echo "sed không chèn được, khôi phục $GRUB"; cp -a "$GRUB.bak" "$GRUB"; exit 1; }
      echo "  đã thêm vào $GRUB: ${NEW[*]}  (bản cũ: $GRUB.bak)"
    fi
    CFG=/boot/grub/grub.cfg; [[ -f /boot/grub2/grub.cfg ]] && CFG=/boot/grub2/grub.cfg
    run grub-mkconfig -o "$CFG"
  else
    echo "KHÔNG tự sửa bootloader (không có grubby/grub-mkconfig)."
    echo "systemd-boot: tự thêm vào dòng 'options' trong /boot/loader/entries/*.conf: ${ADD[*]}"
  fi
fi

# 3. initramfs: ghi vào dracut.conf.d để mọi kernel mới sau này cũng tự nhúng file (dracut -f chỉ rebuild kernel đang chạy)
if command -v dracut >/dev/null; then
  CONF=/etc/dracut.conf.d/99-edid-$CONN.conf
  if (( DRY )); then echo "+ echo 'install_items+=\" $DEST \"' > $CONF"
  else mkdir -p "${CONF%/*}"; echo "install_items+=\" $DEST \"" > "$CONF"; fi
  run dracut -f
else
  echo "Không có dracut nên bỏ qua initramfs (Arch của mày chạy được mà không cần)."
  echo "Sau reboot không thấy mode mới thì thêm $DEST vào FILES=() trong /etc/mkinitcpio.conf rồi chạy: mkinitcpio -P"
fi

if (( DRY )); then echo "[chạy thử -n: chưa ghi gì]"; fi
echo "Xong. Reboot với cáp DP đã cắm, rồi kiểm tra: cat /sys/class/drm/card*-$CONN/edid | wc -c   # kỳ vọng $(stat -c%s "$TMP")"
if command -v grubby >/dev/null; then
  echo "Hoàn tác: mv $DEST.bak $DEST (nếu có), rồi: grubby --update-kernel=ALL --remove-args=\"$PARAM\""
else
  echo "Hoàn tác: mv $DEST.bak $DEST (nếu có), rồi xoá tham số khỏi ${GRUB:-/etc/default/grub} (bản cũ ở .bak) và chạy lại grub-mkconfig -o /boot/grub/grub.cfg"
fi
