#!/bin/bash
set -euo pipefail

WORK="/home/vansh/arch-tablet/ubuntu-touch"
TARBALL="${1:-$WORK/ut-24.04-2-arm64.tar.gz}"
IMG="$WORK/ut-24.04-rootfs.img"
STAGE="$WORK/stage-2404-2"
TWRP_DIR="$WORK/twrp-installer"
OUT_ZIP="$WORK/ubuntu-touch-24.04-halium13-rmp6768-recovery.zip"

if [ "$(id -u)" -ne 0 ]; then
    exec fakeroot bash "$0" "$@"
fi

echo "[1/5] Preparing staging directory at $STAGE..."
rm -rf "$STAGE" "$IMG"
mkdir -p "$STAGE"

echo "[2/5] Extracting Ubuntu Touch 24.04-2.x Noble rootfs..."
tar --numeric-owner -pxzf "$TARBALL" -C "$STAGE"

echo "[3/5] Extracting Halium 13.0 android-rootfs.img..."
mkdir -p "$WORK/halium13-extract"
tar -xJf "$WORK/halium-13-generic-arm64.tar.xz" -C "$WORK/halium13-extract" system/var/lib/lxc/android/android-rootfs.img
mkdir -p "$STAGE/var/lib/lxc/android"
mv "$WORK/halium13-extract/system/var/lib/lxc/android/android-rootfs.img" "$STAGE/var/lib/lxc/android/android-rootfs.img"
rm -rf "$WORK/halium13-extract"

echo "[4/5] Applying Halium 13, SSH (USB RNDIS only), and USB RNDIS fixes..."
mkdir -p "$STAGE/userdata" "$STAGE/android" "$STAGE/var/lib/android-data"

# Restrict SSH to USB RNDIS (10.15.19.82) without root login
ln -sf /lib/systemd/system/ssh.service "$STAGE/etc/systemd/system/multi-user.target.wants/ssh.service"
rm -f "$STAGE/etc/systemd/system/multi-user.target.wants/lxc-android-config-disable-ssh-socket.service"
mkdir -p "$STAGE/etc/ssh/sshd_config.d"
cat > "$STAGE/etc/ssh/sshd_config.d/99-usb-rndis-only.conf" << 'EOF'
ListenAddress 10.15.19.82
PermitRootLogin no
PasswordAuthentication yes
EOF

# Configure USB RNDIS gadget (10.15.19.82/24, fixed MAC)
cat > "$STAGE/usr/local/sbin/usb-rndis.sh" << 'EOF'
#!/bin/sh
set -e
[ -d /sys/kernel/config/usb_gadget ] || mount -t configfs none /sys/kernel/config
G="/sys/kernel/config/usb_gadget/g1"
if [ ! -d "$G" ]; then
    mkdir -p "$G"
    echo 0x18d1 > "$G/idVendor"
    echo 0x4ee7 > "$G/idProduct"
    mkdir -p "$G/strings/0x409"
    echo "0123456789" > "$G/strings/0x409/serialnumber"
    echo "Realme" > "$G/strings/0x409/manufacturer"
    echo "RMP2102-UT" > "$G/strings/0x409/product"
    mkdir -p "$G/configs/c.1/strings/0x409"
    echo "RNDIS" > "$G/configs/c.1/strings/0x409/configuration"
    mkdir -p "$G/functions/rndis.usb0"
    echo "02:11:22:33:44:55" > "$G/functions/rndis.usb0/dev_addr" 2>/dev/null || true
    echo "02:11:22:33:44:56" > "$G/functions/rndis.usb0/host_addr" 2>/dev/null || true
    ln -sf "$G/functions/rndis.usb0" "$G/configs/c.1/"
    UDC=$(ls /sys/class/udc | head -n 1)
    [ -n "$UDC" ] && echo "$UDC" > "$G/UDC"
fi
sleep 1
IFACE=$(ls /sys/class/net | grep -E '^(usb|rndis)' | head -n 1 || true)
if [ -n "$IFACE" ]; then
    ip link set "$IFACE" up
    ip addr replace 10.15.19.82/24 dev "$IFACE"
fi
EOF
chmod 755 "$STAGE/usr/local/sbin/usb-rndis.sh"

cat > "$STAGE/etc/systemd/system/usb-rndis.service" << 'EOF'
[Unit]
Description=USB RNDIS Gadget Networking
After=local-fs.target
Before=ssh.service network.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/usb-rndis.sh

[Install]
WantedBy=multi-user.target
EOF
ln -sf /etc/systemd/system/usb-rndis.service "$STAGE/etc/systemd/system/multi-user.target.wants/usb-rndis.service"

echo "[5/5] Creating 5G ext4 image ($IMG) and packing recovery zip ($OUT_ZIP)..."
/usr/sbin/mke2fs -t ext4 -F -L ut-rootfs -d "$STAGE" "$IMG" 5G
rm -rf "$STAGE"

cp /home/vansh/arch-tablet/halium-boot.img "$TWRP_DIR/boot.img"
gzip -1 -c "$IMG" > "$TWRP_DIR/ut-rootfs.img.gz"
rm -f "$OUT_ZIP"
(cd "$TWRP_DIR" && zip -0 -r "$OUT_ZIP" META-INF boot.img ut-rootfs.img.gz)

echo "Done! 24.04-2.x recovery package ready: $OUT_ZIP"
ls -lh "$IMG" "$OUT_ZIP"
