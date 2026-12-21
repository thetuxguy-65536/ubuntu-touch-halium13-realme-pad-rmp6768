# Known Quirks & Important Notes — Realme Pad (`RMP2102` / `RMP6768`)

1. **Power button freeze:** Pressing the power button multiple times in quick succession can cause touch to stop responding and the screen to stop refreshing. **Fix:** force reboot and avoid spamming the power key.
2. **Rapid orientation changes:** Changing screen orientation repeatedly can trigger the same touch/screen-refresh freeze as #1. **Fix:** force reboot.
3. **Cellular (Data-only / No VoLTE):** Mobile data (LTE) works, but **VoLTE is unsupported** (global Halium/UT quirk) — treat cellular as **data-only** (especially on 4G-only carriers like Jio).
4. **`fastboot update`:** `fastboot update <zip>` will **not** work in either bootloader mode or `fastbootd`. Always extract the fastboot package and run `flash-all.sh` / `flash-all.bat`.
5. **Stock firmware / Halium 11:** Do not expect a working port to Halium 11 on stock Realme UI firmware — it is untested, unsupported (no guarantee from Me), and will likely be much more buggy.
6. **UBports OTAs:** System OTAs are untested; try at your own risk. It is recommended to rely on updates from this repository instead.
7. **Updating an existing UT install:** If an update rolls out in this repository and you already have Ubuntu Touch installed, **do not flash any full recovery/fastboot package** (it will wipe `userdata`). Simply flash the updated `halium-boot.img` via `fastboot` in bootloader mode (`fastboot flash boot halium-boot.img && fastboot reboot`).
8. **Lomiri Restart works:** Surprising to many, hitting **Restart** in the Lomiri power options menu actually works — no need to rely on `sudo reboot` like many other ports!
9. **First-boot language setup freeze:** During setup, choose the language as soon as possible — a bug makes the screen freeze if you wait too long. If it freezes, force reboot and choose the language first.
10. **Waydroid out of space on `/`:** The `waydroid` package can create `/var/lib/waydroid` on the 5 GB `/` loop image (~1.8 GB free), causing `waydroid init` to run out of space. **Fix:** move/symlink it onto `/userdata` (~49 GB free):
    ```bash
    sudo rm -rf /var/lib/waydroid
    sudo mkdir -p /userdata/waydroid
    sudo ln -sfn /userdata/waydroid /var/lib/waydroid
    sudo waydroid init
    ```
11. **IMEI shows `None, None` in Settings -> About:** Cosmetic UI bug in `lomiri-system-settings` (`deviceInfos.imei(i)`). `ofono` reports both real IMEIs on `/ril_0` and `/ril_1`, and LTE data works normally.
12. **Active app title missing in top bar (`24.04-2.x`):** Upstream Lomiri `24.04-2.x` change in `/usr/share/lomiri/Panel/WithoutCutouts/LomiriPanel/Panel.qml` (`panelState.title` is only shown when `root.partialWidth` is `true`).
