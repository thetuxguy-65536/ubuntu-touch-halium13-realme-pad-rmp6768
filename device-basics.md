# Device Basics — Realme Pad (`RMP2102` / `RMP6768`)

## Hardware Key Combinations
- **Power + Volume UP:** Opens a boot selection menu with 3 options:
  - **Recovery**
  - **Fastboot (Bootloader)**
  - **Normal (Regular) Boot**
- **Power + Volume DOWN:** Only opens **stock recovery** — for whatever reason, this combination does **not** boot into any 3rd-party recovery (TWRP, OrangeFox, PitchBlack, etc.). Use **Power + Volume UP** -> **Recovery** (or `adb reboot recovery`) to enter custom recovery.

## Minimum Firmware Requirement
- **Minimum Firmware: `A.09`**
- This is not an Ubuntu Touch requirement itself, but **Neil Chetty's firmware requirement for LineageOS 20** (Android 13 vendor base used by this port). Make sure your tablet is on firmware **`A.09` or newer** before flashing.
