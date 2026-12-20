#!/usr/bin/env python3
import os
import struct
import sys

def pad_to_page(data: bytes, page_size: int = 2048) -> bytes:
    rem = len(data) % page_size
    if rem == 0:
        return data
    return data + b"\x00" * (page_size - rem)

def main():
    out_path = os.path.expanduser("~/arch-tablet/halium-boot.img")
    kernel_path = os.path.expanduser("~/arch-tablet/work/boot-unpacked/out/kernel")
    ramdisk_path = os.path.expanduser("~/arch-tablet/work/halium-initramfs/initramfs.cpio.lz4")
    dtb_path = os.path.expanduser("~/arch-tablet/work/boot-unpacked/out/dtb")

    with open(kernel_path, "rb") as f:
        kernel = f.read()
    with open(ramdisk_path, "rb") as f:
        ramdisk = f.read()
    with open(dtb_path, "rb") as f:
        dtb = f.read()

    page_size = 2048
    kernel_addr = 0x40080000
    ramdisk_addr = 0x47C80000
    second_addr = 0x00000000
    tags_addr = 0x4BC80000
    dtb_addr = 0x4BC80000

    # os_version: (13 << 14) | (0 << 7) | 0 -> 0x00034000; patch 2023-04: ((2023-2000) << 4) | 4 = (23 << 4) | 4 = 0x174
    os_version_val = ((13 << 14) | (0 << 7) | 0) << 11 | (((2023 - 2000) << 4) | 4)

    header_version = 2
    header_size = 1660
    product_name = b""
    cmdline = b"bootopt=64S3,32N2,64N2 androidboot.init_fatal_reboot_target=recovery buildvariant=userdebug"

    # boot_img_hdr_v2:
    # 8s magic, 10I (k_size, k_addr, r_size, r_addr, s_size, s_addr, t_addr, page_size, hdr_ver, os_ver),
    # 16s name, 512s cmdline, 32s id (zeros), 1024s extra_cmdline,
    # I recovery_dtbo_size, Q recovery_dtbo_offset, I header_size, I dtb_size, Q dtb_addr
    hdr = struct.pack(
        "<8s10I16s512s32s1024sIQIIQ",
        b"ANDROID!",
        len(kernel),
        kernel_addr,
        len(ramdisk),
        ramdisk_addr,
        0,
        second_addr,
        tags_addr,
        page_size,
        header_version,
        os_version_val,
        product_name,
        cmdline,
        b"",
        b"",
        0,
        0,
        header_size,
        len(dtb),
        dtb_addr,
    )
    assert len(hdr) == header_size, f"Expected {header_size}, got {len(hdr)}"

    with open(out_path, "wb") as f:
        f.write(pad_to_page(hdr, page_size))
        f.write(pad_to_page(kernel, page_size))
        f.write(pad_to_page(ramdisk, page_size))
        f.write(pad_to_page(dtb, page_size))

    print(f"Wrote {out_path} ({os.path.getsize(out_path)} bytes)")

if __name__ == "__main__":
    main()
