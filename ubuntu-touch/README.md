# Ubuntu Touch 24.04 Noble (Halium 13) for Realme Pad (RMP2102 / RMP6768 / MT8786)

Working Ubuntu Touch **24.04 Noble** (`24.04-2.x`) port on top of **Neil Chetty's LineageOS 20 (Android 13)** (`4.14` kernel, VNDK 33, `gralloc4`, `hwcomposer.mt6768.so`) for **Realme Pad (`RMP2102` / `RMP6768`, `mt8786` / `mt6768`)**.

See [device-basics.md](../device-basics.md) for key combos and firmware requirements, [Install from binary](../Install%20from%20binary.md) to flash prebuilt releases (fastboot or custom recovery), [QUIRKS.md](../QUIRKS.md) for known issues and workarounds, or [BUILD.md](../BUILD.md) for full instructions on building the kernel, `halium-boot.img`, recovery package, and `fastboot` package.

## Hardware & Base
- **SoC:** MediaTek Helio G80 (`mt8786` / `mt6768`)
- **Kernel & Vendor Base:** Neil Chetty's LineageOS 20 (Android 13) `4.14` ([Realme-Pad-Dev/android_kernel_realme_RMP6768](https://github.com/Realme-Pad-Dev/android_kernel_realme_RMP6768)), with UT defconfig and `hci_core.c` additions in this repository (`CONFIG_CGROUP_PIDS`, `CONFIG_DEVTMPFS`, `CONFIG_USER_NS`, `CONFIG_IPC_NS`, `CONFIG_SYSVIPC`, `CONFIG_POSIX_MQUEUE`, `CONFIG_BT_HCIVHCI`, `CONFIG_RFKILL`, `CONFIG_BT_RFCOMM`, `CONFIG_BT_BNEP`, `CONFIG_BT_HIDP`; Boot Header v2, `gzip` kernel, `dtb`)
- **Display:** `1200x2000` DSI (`Mali-G52 MC2`, `allocator@4.0-service-mediatek`, `composer@2.1-service`)
- **Dynamic Partitions (`super`):** `system`, `vendor` (`erofs`), `product`, `odm` (`erofs`), `system_ext`

## Key Fixes Included in `initramfs/init` & Build Scripts
1. `dynparts` (`initramfs/src/dynparts.c`) — static ARM64 binary using `dm_ioctl` `4.0.0` to map `super` (`mmcblk0p44`) dynamic partitions, plus `mdev -s` and `/dev/ptmx -> /dev/pts/ptmx`.
2. Unencrypted `ext4` `userdata` (`mmcblk0p46`) + loop-mounted `ut-rootfs.img` + `/userdata/home` bind-mounted to `/home` for full `userdata` storage capacity.
3. `erofs` support patched into `mount-android-partitions` for `vendor` and `odm`.
4. `lxc@android` config: `lxc.namespace.keep = net user ipc`, `sys_boot` dropped, `lxc.init.cmd = /init`.
5. `no-namespace.conf` systemd drop-ins for `226/NAMESPACE` units (`systemd-resolved`, `systemd-hostnamed`, `systemd-timesyncd`, `upower`, `biometryd`, `update-machine-info-from-deviceinfo`).
6. `lomiri-system-compositor`: `--console-provider=none --disable-overlays=true --enable-num-framebuffers-quirk=false`.
7. `/dev/ion` `0666` udev rule (`99-android-ion.rules`) for `phablet` `gralloc4` buffer allocation.
8. `libinput` quirks (`/etc/libinput/local-overrides.quirks`) disabling `ABS_MT_WIDTH_MAJOR` and `ABS_MT_PRESSURE` on `touchpanel` (`AttrEventCode=-` for `libinput` 1.25+ on 24.04).
9. Tablet UI scaling (`GRID_UNIT_PX=14`, `QTWEBKIT_DPR=1.75`, `FORM_FACTOR=tablet`).
10. `graphical.target` default (`lxc-android-config-charger-generator` disabled) + `HandlePowerKey=ignore` + `repowerd` masked.
11. `mtk-wifi.service` (`/dev/wmtWifi` + `NetworkManager` `wlan0`-only config).
12. **Bluetooth:** `CONFIG_BT_HCIVHCI=y` + `CONFIG_RFKILL=y` in kernel for `bluebinder` (`/dev/vhci`) + `android.hardware.bluetooth@1.0-service-mediatek`.
13. **LTE / Cellular:** `ofono-binder-plugin` configured via `/etc/ofono/binder.conf` (`/ril_0`, `/ril_1`) and `ofono.service.d/zz-binder.conf` for MediaTek `IRadio` HAL.
14. **Password Wizard:** `phablet` is left as a clean `extrausers` account (no `chpasswd` pre-seed) so the setup wizard and Settings PIN/passphrase work properly.
15. `backlight-on.service` & `power-button.service` (`mtk-kpd` `KEY_POWER` toggles `/sys/class/leds/lcd-backlight/brightness`).
16. USB RNDIS (`10.15.19.82/24`, `usb-moded` masked) + `ssh.service` enabled.

## Known Quirks & Important Notes
1. **Power button freeze:** Pressing the power button multiple times in quick succession can cause touch to stop responding and the screen to stop refreshing. **Fix:** force reboot and avoid spamming the power key.
2. **Rapid orientation changes:** Messing around with screen orientation too much can trigger the same touch/screen-refresh freeze as #1. **Fix:** force reboot.
3. **Cellular (Data-only / No VoLTE):** Mobile data (LTE) works, but **VoLTE is unsupported** (global Halium/UT quirk) — treat cellular as **data-only** (especially on 4G-only carriers like Jio).
4. **`fastboot update`:** `fastboot update <zip>` will **not** work in either bootloader mode or `fastbootd`. Always extract the fastboot package and run `flash-all.sh` / `flash-all.bat`.
5. **Stock firmware / Halium 11:** Do not expect a working port to Halium 11 on stock Realme UI firmware — it is untested, unsupported (no guarantee from Me), and will likely be much more buggy.
6. **UBports OTAs:** System OTAs are untested; try at your own risk. It is recommended to rely on updates from this repository instead.
7. **Updating an existing UT install:** If an update rolls out in this repository and you already have Ubuntu Touch installed, **do not flash any full recovery/fastboot package** (it will wipe `userdata`). Simply flash the updated `halium-boot.img` via `fastboot` in bootloader mode (`fastboot flash boot halium-boot.img && fastboot reboot`).
8. **Lomiri Restart works:** Surprising to many, hitting **Restart** in the Lomiri power options menu actually works — no need to rely on `sudo reboot` like many other ports!
9. **First-boot language setup freeze:** During setup, choose the language as soon as possible — a bug makes the screen freeze if you wait too long. If it freezes, force reboot and choose the language first.

## Repository Layout
- `initramfs/src/dynparts.c` — Dynamic partition mapper for `super`
- `initramfs/init` — Halium 13 initramfs `init` + automatic rootfs patcher
- `initramfs/pack-boot-v2.py` — Android boot image v2 packer
- `scripts/build-ut-2404-rootfs.sh` — Builds `ut-24.04-rootfs.img` and packs the flashable recovery package (`ubuntu-touch-24.04-halium13-rmp6768-recovery.zip`)
- `scripts/build-ut-2404-fastboot.sh` — Builds the flashable fastboot package (`ubuntu-touch-24.04-halium13-rmp6768-fastboot.zip`)
- `recovery-package/` — Flashable custom recovery zip `META-INF` (`update-binary`, compatible with TWRP, OrangeFox, PitchBlack, and other custom recoveries)
- `notes/` — Device `boot-header.txt`, `halium13-graphics.txt`, and `block-layout.txt`

## Credits & Contributors
- **Neil Chetty (`neilchetty`) & Realme-Pad-Dev** — LineageOS 20 (Android 13) ROM, vendor, and `4.14` kernel ([android_kernel_realme_RMP6768](https://github.com/Realme-Pad-Dev/android_kernel_realme_RMP6768)) for Realme Pad (`RMP6768` / `RMP2102`)
- **UBports & Halium Project** — Ubuntu Touch 24.04 Noble rootfs and Halium 13.0 generic `arm64` GSI/adaptation
- **Me** — Halium 13 initramfs (`dynparts`), Lomiri/Mir/touch/Bluetooth/LTE/backlight/Wi-Fi bring-up, and recovery package

## Licenses & Source Correspondence (GPLv2)
- **Linux `4.14` Kernel ([COPYING](../COPYING), GPLv2):** Complete corresponding source code (including `RMP6768_defconfig`, `net/bluetooth/hci_core.c`, and MediaTek `drivers/` Makefiles) is hosted in this repository.
- **Initramfs (`dynparts.c` & `init`):** Included in full source form under `ubuntu-touch/initramfs/`.
- **BusyBox (`v1.38.0`, Ubuntu `1:1.38.0-3ubuntu5`, GPLv2):** Bundled static binary in `halium-boot.img`; corresponding source is available from Ubuntu (`apt-get source busybox-static` / [launchpad.net/ubuntu/+source/busybox](https://launchpad.net/ubuntu/+source/busybox)).
- **Ubuntu Touch Rootfs & Halium 13:** Built from [UBports CI](https://ci.ubports.com/) (`24.04-1.x`) and [Halium Project](https://github.com/Halium).
- **LineageOS 20 (`RMP6768`) Base (`super.img`, `dtbo.img`, `vbmeta*.img`):** Sourced from Neil Chetty's LineageOS 20 build ([Realme-Pad-Dev](https://github.com/Realme-Pad-Dev)).
