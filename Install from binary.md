# Install Ubuntu Touch from Binary Releases (Realme Pad `RMP2102` / `RMP6768`)

> **Warning:** Both methods below wipe `userdata` (all internal storage, apps, and data). Back up anything important before proceeding.

## Prerequisites
- **Unlocked bootloader** on Realme Pad (`RMP2102` / `RMP6768`)
- `adb` and `fastboot` installed on your PC
- Release files from the [20261220 Release](https://github.com/thetuxguy-65536/ubuntu-touch-halium13-realme-pad-rmp6768/releases/tag/20261220) (choose **24.04 Noble** or **20.04 Focal**)

---

## Method 1: Fastboot Package (Direct from Stock Realme UI or any ROM)

Use this if you are on **Stock Realme UI** (with an unlocked bootloader) and want to flash everything in one step from `fastboot`, without needing a custom recovery first.

> **Important:** Extract the zip and run `flash-all.sh` / `flash-all.bat` — **do not** use `fastboot update <zip>` (AOSP `fastboot update` does not support `super.img`).

1. Download **`ubuntu-touch-24.04-halium13-rmp6768-fastboot.zip`** (or `20.04`) from Releases and extract it.
2. Boot the tablet into **Bootloader (`fastboot`)** mode:
   - From Android/recovery: `adb reboot bootloader`
   - Or power off and hold **Volume Down + Power** until fastboot appears.
3. Verify your tablet is detected:
   ```bash
   fastboot devices
   ```
4. Flash all partitions (`vbmeta*`, `dtbo`, `boot`, LineageOS 20 `super`, and `userdata`):
   - **Linux / macOS:**
     ```bash
     sh flash-all.sh
     ```
   - **Windows:**
     Double-click or run `flash-all.bat`.
5. The tablet will automatically reboot into Ubuntu Touch.

---

## Method 2: Custom Recovery (Flash LineageOS 20 First, then Ubuntu Touch)

Use this if you prefer flashing through a custom recovery (**TWRP**, **OrangeFox**, **PitchBlack**, etc.).

### Step 1: Install LineageOS 20 (`RMP6768`) Base
*(Skip this step if you are already running Neil Chetty's LineageOS 20 `RMP6768`.)*
1. Boot into your custom recovery.
2. Flash the **LineageOS 20 (`RMP6768`) recovery ROM** zip (this installs the required Android 13 `super` dynamic partitions — `system`, `vendor`, `product`, `odm`, `system_ext` — along with `dtbo` and `vbmeta`).
3. Reboot back into **Recovery**.

### Step 2: Flash Ubuntu Touch Recovery Package
1. Download **`ubuntu-touch-24.04-halium13-rmp6768-recovery.zip`** (or `20.04`) from Releases.
2. Flash it in recovery:
   - Either copy it to the device / SD card and select **Install** in recovery, **or** run via ADB:
     ```bash
     adb push ubuntu-touch-24.04-halium13-rmp6768-recovery.zip /tmp/
     adb shell twrp install /tmp/ubuntu-touch-24.04-halium13-rmp6768-recovery.zip
     ```
   *(The installer formats `userdata` as unencrypted `ext4`, extracts `ut-rootfs.img`, and flashes `halium-boot.img` to `boot`.)*
3. Reboot to **System**.

---

## Updating `boot.img` Only
If a newer standalone `halium-boot.img` is released, you can update it without wiping `userdata`:
```bash
fastboot flash boot halium-boot.img
fastboot reboot
```
