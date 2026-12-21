#!/bin/bash
set -euo pipefail

WORK="/home/vansh/arch-tablet/ubuntu-touch"
ROM_ZIP="${1:-/home/vansh/Downloads/lineage-20.0-20230417-UNOFFICIAL-RMP6768-recovery-signed.zip}"
ROOTFS_IMG="${2:-$WORK/ut-24.04-rootfs.img}"
BOOT_IMG="/home/vansh/arch-tablet/halium-boot.img"
STAGE="$WORK/fastboot-stage"
OUT_ZIP="${3:-$WORK/ubuntu-touch-24.04-halium13-rmp6768-fastboot.zip}"

for f in "$ROM_ZIP" "$ROOTFS_IMG" "$BOOT_IMG"; do
    [ -f "$f" ] || { echo "Missing required file: $f"; exit 1; }
done

rm -rf "$STAGE"
mkdir -p "$STAGE/rom" "$STAGE/ud" "$STAGE/pkg"

echo "[1/5] Extracting LineageOS 20 firmware & dynamic partitions from $(basename "$ROM_ZIP")..."
unzip -q -o "$ROM_ZIP" \
    dtbo.img vbmeta.img vbmeta_system.img vbmeta_vendor.img \
    system.new.dat.br system.transfer.list \
    vendor.new.dat.br vendor.transfer.list \
    product.new.dat.br product.transfer.list \
    odm.new.dat.br odm.transfer.list \
    system_ext.new.dat.br system_ext.transfer.list \
    -d "$STAGE/rom"

cp "$STAGE/rom/dtbo.img" "$STAGE/rom/vbmeta.img" "$STAGE/rom/vbmeta_system.img" "$STAGE/rom/vbmeta_vendor.img" "$STAGE/pkg/"
cp "$BOOT_IMG" "$STAGE/pkg/boot.img"

echo "[2/5] Decompressing *.new.dat.br -> raw partition images & building super.img..."
python3 - "$STAGE/rom" "$STAGE/super_raw.img" << 'PYEOF'
import brotli, hashlib, os, struct, sys

rom_dir, super_path = sys.argv[1], sys.argv[2]
PARTS = ["system", "vendor", "product", "odm", "system_ext"]
BLOCK_SIZE = 4096
SUPER_SIZE = 5368709120  # 5 GiB (5364514816 group max)

def sdat2img(transfer_path, dat_path, out_path):
    with open(transfer_path, "r") as f:
        lines = [l.strip() for l in f if l.strip()]
    version = int(lines[0])
    new_blocks = int(lines[1])
    commands = []
    max_blk = new_blocks
    idx = 2 if version == 1 else 4
    for line in lines[idx:]:
        parts = line.split(" ")
        cmd = parts[0]
        if cmd in ("erase", "new", "zero"):
            nums = [int(x) for x in parts[1].split(",")]
            ranges = [(nums[i], nums[i + 1]) for i in range(1, len(nums), 2)]
            for _, end in ranges:
                if end > max_blk:
                    max_blk = end
            commands.append((cmd, ranges))
    with open(dat_path, "rb") as dat, open(out_path, "wb") as out:
        out.truncate(max_blk * BLOCK_SIZE)
        for cmd, ranges in commands:
            if cmd == "new":
                for begin, end in ranges:
                    out.seek(begin * BLOCK_SIZE)
                    out.write(dat.read((end - begin) * BLOCK_SIZE))

part_imgs = {}
for p in PARTS:
    dat_path = os.path.join(rom_dir, f"{p}.new.dat")
    with open(os.path.join(rom_dir, f"{p}.new.dat.br"), "rb") as f_in, open(dat_path, "wb") as f_out:
        f_out.write(brotli.decompress(f_in.read()))
    img_path = os.path.join(rom_dir, f"{p}.img")
    sdat2img(os.path.join(rom_dir, f"{p}.transfer.list"), dat_path, img_path)
    os.remove(dat_path)
    part_imgs[p] = img_path

# Write super_raw.img with LpMetadata v10.0
align = 1048576  # 1 MiB
cur_offset = align
extents = []
partitions_raw = b""
extents_raw = b""

for idx, p in enumerate(PARTS):
    sz = os.path.getsize(part_imgs[p])
    # Align size up to 4096
    sectors = (sz + 511) // 512
    partitions_raw += struct.pack("<36sIIII", p.encode("ascii"), 0x1, idx, 1, 0)
    extents_raw += struct.pack("<QIQI", sectors, 0, cur_offset // 512, 0)
    extents.append((p, part_imgs[p], cur_offset, sz))
    cur_offset = ((cur_offset + sz + align - 1) // align) * align

groups_raw = struct.pack("<36sIQ", b"main", 0, 5364514816)
bdevs_raw = struct.pack("<QII36sI", 2048, align, 0, b"super", 0)  # first_logical_sector=2048 (1 MiB)

tables = partitions_raw + extents_raw + groups_raw + bdevs_raw
tables_sha = hashlib.sha256(tables).digest()

off_p = 0
off_e = off_p + len(partitions_raw)
off_g = off_e + len(extents_raw)
off_b = off_g + len(groups_raw)

hdr_wo_crc = struct.pack(
    "<IHHI32sI32s" + "III" * 4,
    0x414C5030, 10, 0, 128, b"\x00" * 32, len(tables), tables_sha,
    off_p, len(PARTS), 52,
    off_e, len(PARTS), 24,
    off_g, 1, 48,
    off_b, 1, 56,
)
hdr_crc = hashlib.sha256(hdr_wo_crc).digest()
hdr = hdr_wo_crc[:12] + hdr_crc + hdr_wo_crc[44:]

geom_wo_crc = struct.pack("<II32sIII", 0x616C4467, 52, b"\x00" * 32, 65536, 2, 4096)
geom_crc = hashlib.sha256(geom_wo_crc).digest()
geom = geom_wo_crc[:8] + geom_crc + geom_wo_crc[40:]

with open(super_path, "wb") as out:
    out.truncate(SUPER_SIZE)
    out.seek(4096); out.write(geom)
    out.seek(8192); out.write(geom)
    out.seek(12288); out.write(hdr + tables)
    out.seek(12288 + 65536); out.write(hdr + tables)
    for p, path, off, sz in extents:
        out.seek(off)
        with open(path, "rb") as src:
            while True:
                buf = src.read(4 * 1024 * 1024)
                if not buf:
                    break
                out.write(buf)
        print(f"  packed {p}: {sz} bytes @ 0x{off:x}")
PYEOF

echo "[3/5] Verifying super_raw.img with dynparts --dry-run..."
qemu-aarch64-static /home/vansh/arch-tablet/work/halium-initramfs/rootfs/bin/dynparts --dry-run "$STAGE/super_raw.img"
img2simg "$STAGE/super_raw.img" "$STAGE/pkg/super.img"
rm -f "$STAGE/super_raw.img" "$STAGE/rom"/*.img

echo "[4/5] Building sparse userdata.img with ut-rootfs.img..."
cp "$ROOTFS_IMG" "$STAGE/ud/ut-rootfs.img"
/usr/sbin/mke2fs -t ext4 -F -L userdata -d "$STAGE/ud" "$STAGE/userdata_raw.img" 6G
img2simg "$STAGE/userdata_raw.img" "$STAGE/pkg/userdata.img"
rm -f "$STAGE/userdata_raw.img" "$STAGE/ud/ut-rootfs.img"

echo "[5/5] Writing fastboot scripts & packing $OUT_ZIP..."
cat > "$STAGE/pkg/android-info.txt" << 'EOF'
require board=oppo8786
EOF

cat > "$STAGE/pkg/flash-all.sh" << 'EOF'
#!/bin/sh
set -e
DIR="$(cd "$(dirname "$0")" && pwd)"
fastboot flash vbmeta "$DIR/vbmeta.img"
fastboot flash vbmeta_system "$DIR/vbmeta_system.img"
fastboot flash vbmeta_vendor "$DIR/vbmeta_vendor.img"
fastboot flash dtbo "$DIR/dtbo.img"
fastboot flash boot "$DIR/boot.img"
fastboot flash super "$DIR/super.img"
fastboot flash userdata "$DIR/userdata.img"
fastboot reboot
EOF
chmod +x "$STAGE/pkg/flash-all.sh"

cat > "$STAGE/pkg/flash-all.bat" << 'EOF'
@echo off
set DIR=%~dp0
fastboot flash vbmeta "%DIR%vbmeta.img"
fastboot flash vbmeta_system "%DIR%vbmeta_system.img"
fastboot flash vbmeta_vendor "%DIR%vbmeta_vendor.img"
fastboot flash dtbo "%DIR%dtbo.img"
fastboot flash boot "%DIR%boot.img"
fastboot flash super "%DIR%super.img"
fastboot flash userdata "%DIR%userdata.img"
fastboot reboot
EOF

rm -f "$OUT_ZIP"
(cd "$STAGE/pkg" && zip -9 -r "$OUT_ZIP" .)
rm -rf "$STAGE"

echo "Done! Fastboot package ready: $OUT_ZIP"
ls -lh "$OUT_ZIP"
