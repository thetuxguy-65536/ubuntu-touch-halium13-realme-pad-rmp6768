#!/bin/bash
set -euo pipefail

WORK="/home/vansh/arch-tablet/ubuntu-touch"
IMG="$WORK/ut-24.04-rootfs.img"
MNT="$WORK/mnt-2404"
TWRP_DIR="$WORK/twrp-installer"
OUT_ZIP="$WORK/ubuntu-touch-24.04-halium13-rmp6768-recovery.zip"

if [ "$(id -u)" -ne 0 ]; then
    echo "Run with: sudo bash $0"
    exit 1
fi

echo "[1/6] Creating 5G sparse ext4 image at $IMG..."
rm -f "$IMG"
truncate -s 5G "$IMG"
mkfs.ext4 -F -L ut-rootfs "$IMG"

mkdir -p "$MNT"
mount -o loop "$IMG" "$MNT"
trap 'umount -l "$MNT" 2>/dev/null || true' EXIT

echo "[2/6] Extracting Ubuntu Touch 24.04 Noble rootfs..."
tar --numeric-owner -pxzf "$WORK/ut-24.04-arm64.tar.gz" -C "$MNT"

echo "[3/6] Extracting Halium 13.0 android-rootfs.img..."
mkdir -p "$WORK/halium13-extract"
tar -xJf "$WORK/halium-13-generic-arm64.tar.xz" -C "$WORK/halium13-extract" system/var/lib/lxc/android/android-rootfs.img
mkdir -p "$MNT/var/lib/lxc/android"
mv "$WORK/halium13-extract/system/var/lib/lxc/android/android-rootfs.img" "$MNT/var/lib/lxc/android/android-rootfs.img"
rm -rf "$WORK/halium13-extract"

echo "[4/6] Applying Halium 13 / 4.14 daemon, SSH, password-wizard, and USB RNDIS fixes..."
mkdir -p "$MNT/userdata" "$MNT/android" "$MNT/var/lib/android-data"

# Ensure SSH is enabled on boot with key + password auth
ln -sf /lib/systemd/system/ssh.service "$MNT/etc/systemd/system/multi-user.target.wants/ssh.service"
rm -f "$MNT/etc/systemd/system/multi-user.target.wants/lxc-android-config-disable-ssh-socket.service"
sed -i 's/^#*PasswordAuthentication.*/PasswordAuthentication yes/' "$MNT/etc/ssh/sshd_config"
sed -i 's/^#*PermitRootLogin.*/PermitRootLogin yes/' "$MNT/etc/ssh/sshd_config"
if [ -f /home/vansh/.ssh/id_ed25519.pub ]; then
    mkdir -p "$MNT/root/.ssh" "$MNT/home/phablet/.ssh"
    cp /home/vansh/.ssh/id_ed25519.pub "$MNT/root/.ssh/authorized_keys"
    cp /home/vansh/.ssh/id_ed25519.pub "$MNT/home/phablet/.ssh/authorized_keys"
    chmod 700 "$MNT/root/.ssh" "$MNT/home/phablet/.ssh"
    chmod 600 "$MNT/root/.ssh/authorized_keys" "$MNT/home/phablet/.ssh/authorized_keys"
    chroot "$MNT" chown -R 32011:32011 /home/phablet/.ssh || true
fi

# Set root password for emergency SSH, but DO NOT run chpasswd on phablet:
# phablet is an extrausers account (/var/lib/extrausers/shadow). Leaving its hash
# empty keeps LomiriSecurityPrivacyPanel in Swipe mode on first boot so the
# setup wizard prompts for PIN/passphrase and Settings can change it cleanly.
chroot "$MNT" /bin/bash -c "echo 'root:ubuntu' | chpasswd" || true

# Configure USB RNDIS gadget (10.15.19.82/24, fixed MAC)
cat > "$MNT/usr/local/sbin/usb-rndis.sh" << 'EOF'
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
chmod 755 "$MNT/usr/local/sbin/usb-rndis.sh"

cat > "$MNT/etc/systemd/system/usb-rndis.service" << 'EOF'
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
ln -sf /etc/systemd/system/usb-rndis.service "$MNT/etc/systemd/system/multi-user.target.wants/usb-rndis.service"

echo "[5/6] Syncing and unmounting $MNT..."
sync
umount "$MNT"
trap - EXIT

echo "[6/6] Packing TWRP flashable zip at $OUT_ZIP..."
cp /home/vansh/arch-tablet/halium-boot.img "$TWRP_DIR/boot.img"
gzip -1 -c "$IMG" > "$TWRP_DIR/ut-rootfs.img.gz"
rm -f "$OUT_ZIP"
(cd "$TWRP_DIR" && zip -0 -r "$OUT_ZIP" META-INF boot.img ut-rootfs.img.gz)
chown vansh:vansh "$IMG" "$TWRP_DIR/ut-rootfs.img.gz" "$OUT_ZIP" 2>/dev/null || true

echo "Done! Recovery package ready: $OUT_ZIP"
ls -lh "$IMG" "$OUT_ZIP"
