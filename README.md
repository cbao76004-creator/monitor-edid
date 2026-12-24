# EDID AG2717QS1 (2560x1440 @ 170Hz, DisplayPort)

EDID (dữ liệu màn hình tự khai báo) đã sửa cho màn AG2717QS1, dùng khi cắm DP chỉ nhận 640x480.

## Lỗi

Đọc 256 byte đầu của EDID qua cáp DP: block 1 (CTA-861) có checksum `0x00`, đúng phải là `0xac`.
Đó là byte duy nhất khác với `2k_170hz_fixed.bin` trong 256 byte này. Block 2 (DisplayID, chứa mode 170Hz) chưa đọc trực tiếp được để so.

## Cài (Linux)

**CẢNH BÁO RỦI RO:** script sửa kernel parameter và bootloader; EDID sai có thể làm cổng DP đen hình. Chuẩn bị sẵn cáp HDMI hoặc snapshot. Chỉ dùng cho đúng model này.

```bash
ls /sys/class/drm/                                                   # tìm tên cổng, vd DP-2
./edid-install.sh -n -r 170 2k_170hz_fixed.bin DP-2 monitor_2k.bin   # chạy thử, không ghi gì
./edid-install.sh -r 170 2k_170hz_fixed.bin DP-2 monitor_2k.bin
```

Reboot, rồi kiểm tra: `wc -c < /sys/class/drm/card1-DP-2/edid` phải ra `384` (số `card` có thể khác).

SHA-256: `5557090b20ab6b73696baa2b592daa898652284d47e82e26ae701e333639bdf8`

## Gentoo: một dòng (root)

```bash
wget -qO- https://raw.githubusercontent.com/cbao76004-creator/monitor-edid/main/gentoo.sh | bash
```
