# Building Ubuntu Touch 24.04 (Halium 13) for Realme Pad (`RMP2102` / `RMP6768`)

This guide covers building the custom `4.14` kernel, Halium 13 `halium-boot.img`, Ubuntu Touch `24.04` rootfs, custom recovery zip, and `fastboot` package from this repository.

> Note: `build.sh` at the repository root is the legacy LineageOS Android AnyKernel3 script and is **not** used for Ubuntu Touch.

---

## 1. Host Prerequisites (Debian / Ubuntu x86_64)

```bash
sudo apt update
sudo apt install -y \
  build-essential bc bison flex libssl-dev libelf-dev \
  gcc-aarch64-linux-gnu binutils-aarch64-linux-gnu \
  cpio gzip xz-utils zip unzip e2fsprogs \
  android-sdk-libsparse-utils mkbootimg python3 python3-brotli \
  qemu-user-static curl
```

---

## 2. Required Source Artifacts

1. **UBports 24.04 Noble `arm64` rootfs** (`ubuntu-touch-android9plus-rootfs-arm64.tar.gz`):
   Download from UBports CI (`ubports/24.04-1.x` -> `ubuntu-touch-android9plus-rootfs-arm64.tar.gz`).
2. **Halium 13.0 generic `android-rootfs.img`** (`halium-13-generic-arm64.tar.xz`):
   Contains `system/var/lib/lxc/android/android-rootfs.img`.
3. **LineageOS 20 (Android 13) recovery ROM for `RMP6768`**:
   Needed for:
   - `dtb` (extracted from `boot.img` inside the ROM)
   - `super.img`, `dtbo.img`, `vbmeta*.img` (for the `fastboot` package, or pre-installed on the device).

---

## 3. Build the Kernel (`Image.gz`)

From the repository root:

```bash
make O=out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- RMP6768_defconfig
make O=out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j"$(nproc)" Image.gz
```

Output: `out/arch/arm64/boot/Image.gz`

---

## 4. Build `halium-boot.img` (Kernel + Initramfs + `dynparts`)

### 4.1 Compile `dynparts` (static ARM64)
```bash
aarch64-linux-gnu-gcc -static -O2 -Wall \
  ubuntu-touch/initramfs/src/dynparts.c -o dynparts
```

### 4.2 Assemble the Initramfs
Create a working rootfs directory containing:
- Static ARM64 `busybox` at `bin/busybox` (and `bin/sh -> busybox`)
- Compiled `dynparts` at `bin/dynparts`
- `ubuntu-touch/initramfs/init` at `init` (`chmod 755 init`)

Pack the cpio archive:
```bash
(cd initramfs-rootfs && find . | cpio -o -H newc --quiet | gzip -9 > ../halium-initramfs.cpio.gz)
```

### 4.3 Extract `dtb` from LineageOS 20 `boot.img`
```bash
unzip -p lineage-20.0-*-RMP6768-recovery-signed.zip boot.img > los-boot.img
unpack_bootimg --boot_img los-boot.img --out los-boot-split
# Uses los-boot-split/dtb
```

### 4.4 Pack `halium-boot.img` (Android Boot Header v2)
```bash
python3 ubuntu-touch/initramfs/pack-boot-v2.py \
  --kernel out/arch/arm64/boot/Image.gz \
  --ramdisk halium-initramfs.cpio.gz \
  --dtb los-boot-split/dtb \
  --pagesize 2048 \
  --base 0x40000000 \
  --kernel_offset 0x00080000 \
  --ramdisk_offset 0x07c80000 \
  --tags_offset 0x0bc80000 \
  --dtb_offset 0x0bc80000 \
  --header_version 2 \
  --os_version 13.0.0 \
  --os_patch_level 2023-04 \
  --cmdline "bootopt=64S3,32N2,64N2 androidboot.init_fatal_reboot_target=recovery buildvariant=userdebug" \
  -o halium-boot.img
```

*(If using Ubuntu's `/usr/bin/mkbootimg` and it fails on `from gki.generate_gki_certificate`, stub out that import in a local copy since header v2 does not use GKI certificates.)*

---

## 5. Build Rootfs & Custom Recovery Package

Place `ut-24.04-arm64.tar.gz`, `halium-13-generic-arm64.tar.xz`, `halium-boot.img`, and `ubuntu-touch/recovery-package/` in your build working directory (see paths at the top of `ubuntu-touch/scripts/build-ut-2404-rootfs.sh`), then run:

```bash
sudo bash ubuntu-touch/scripts/build-ut-2404-rootfs.sh
```

This creates:
- `ut-24.04-rootfs.img` (5 GB sparse `ext4` image with `android-rootfs.img`, SSH, and USB RNDIS `10.15.19.82/24`, keeping `phablet` in clean `extrausers` Swipe mode so the first-boot PIN/passphrase wizard works)
- `ubuntu-touch-24.04-halium13-rmp6768-recovery.zip` (flashable in TWRP, OrangeFox, PitchBlack, or any custom recovery).

---

## 6. Build the Fastboot Package

Once `ut-24.04-rootfs.img` and `halium-boot.img` are built:

```bash
bash ubuntu-touch/scripts/build-ut-2404-fastboot.sh /path/to/lineage-20.0-*-RMP6768-recovery-signed.zip
```

This builds `ubuntu-touch-24.04-halium13-rmp6768-fastboot.zip` containing:
- `super.img` (sparse `LpMetadata` v10.0 dynamic partitions from LineageOS 20, verified with `dynparts --dry-run`)
- `boot.img` (`halium-boot.img`)
- `dtbo.img`, `vbmeta.img`, `vbmeta_system.img`, `vbmeta_vendor.img`
- `userdata.img` (sparse `ext4` containing `ut-rootfs.img`)
- `flash-all.sh`, `flash-all.bat`, and `android-info.txt`

---

## 7. Flashing

### Option A: Custom Recovery (TWRP / OrangeFox / PitchBlack)
*(Requires LineageOS 20 `super` already installed, or flash LineageOS 20 first.)*
```bash
adb push ubuntu-touch-24.04-halium13-rmp6768-recovery.zip /tmp/
adb shell twrp install /tmp/ubuntu-touch-24.04-halium13-rmp6768-recovery.zip
adb reboot
```

### Option B: Fastboot (works from Stock or LineageOS)
Extract `ubuntu-touch-24.04-halium13-rmp6768-fastboot.zip` and run in bootloader mode (**do not** use `fastboot update <zip>`):
```bash
sh flash-all.sh
```
*(On Windows, run `flash-all.bat`.)*

### Option C: Updating `boot.img` only
```bash
fastboot flash boot halium-boot.img && fastboot reboot
```
