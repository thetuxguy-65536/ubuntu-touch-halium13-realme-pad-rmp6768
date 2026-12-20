#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/dm-ioctl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <unistd.h>

#define LP_METADATA_GEOMETRY_MAGIC 0x616c4467
#define LP_METADATA_HEADER_MAGIC   0x414c5030
#define LP_TARGET_TYPE_LINEAR      0
#define LP_PARTITION_ATTR_READONLY 0x1

struct __attribute__((packed)) LpMetadataTableDescriptor {
    uint32_t offset;
    uint32_t num_entries;
    uint32_t entry_size;
};

struct __attribute__((packed)) LpMetadataHeader {
    uint32_t magic;
    uint16_t major_version;
    uint16_t minor_version;
    uint32_t header_size;
    uint8_t  header_checksum[32];
    uint32_t tables_size;
    uint8_t  tables_checksum[32];
    struct LpMetadataTableDescriptor partitions;
    struct LpMetadataTableDescriptor extents;
    struct LpMetadataTableDescriptor groups;
    struct LpMetadataTableDescriptor block_devices;
};

struct __attribute__((packed)) LpMetadataPartition {
    char     name[36];
    uint32_t attributes;
    uint32_t first_extent_index;
    uint32_t num_extents;
    uint32_t group_index;
};

struct __attribute__((packed)) LpMetadataExtent {
    uint64_t num_sectors;
    uint32_t target_type;
    uint64_t target_data;
    uint32_t target_source;
};

static int dm_create_linear(int ctrl_fd, const char *name, const char *dev_mm,
                            uint64_t num_sectors, uint64_t start_sector,
                            int readonly, dev_t *out_dev) {
    uint8_t buf[16384];
    struct dm_ioctl *dmi = (struct dm_ioctl *)buf;

    memset(buf, 0, sizeof(buf));
    dmi->version[0] = 4;
    dmi->version[1] = 0;
    dmi->version[2] = 0;
    dmi->data_size = sizeof(buf);
    snprintf(dmi->name, sizeof(dmi->name), "%s", name);
    if (readonly)
        dmi->flags |= DM_READONLY_FLAG;

    if (ioctl(ctrl_fd, DM_DEV_CREATE, dmi) < 0) {
        if (errno != EBUSY) {
            perror("DM_DEV_CREATE");
            return -1;
        }
    }

    memset(buf, 0, sizeof(buf));
    dmi->version[0] = 4;
    dmi->version[1] = 0;
    dmi->version[2] = 0;
    dmi->data_size = sizeof(buf);
    dmi->data_start = sizeof(struct dm_ioctl);
    dmi->target_count = 1;
    snprintf(dmi->name, sizeof(dmi->name), "%s", name);
    if (readonly)
        dmi->flags |= DM_READONLY_FLAG;

    struct dm_target_spec *spec = (struct dm_target_spec *)(buf + dmi->data_start);
    spec->sector_start = 0;
    spec->length = num_sectors;
    snprintf(spec->target_type, sizeof(spec->target_type), "linear");

    char *params = (char *)(spec + 1);
    int plen = snprintf(params, 256, "%s %llu", dev_mm, (unsigned long long)start_sector);
    size_t total_target = sizeof(*spec) + (size_t)plen + 1;
    total_target = (total_target + 7) & ~7ULL;
    spec->next = (uint32_t)total_target;
    dmi->data_size = (uint32_t)(dmi->data_start + total_target);

    if (ioctl(ctrl_fd, DM_TABLE_LOAD, dmi) < 0) {
        perror("DM_TABLE_LOAD");
        return -1;
    }

    memset(buf, 0, sizeof(buf));
    dmi->version[0] = 4;
    dmi->version[1] = 0;
    dmi->version[2] = 0;
    dmi->data_size = sizeof(buf);
    snprintf(dmi->name, sizeof(dmi->name), "%s", name);

    if (ioctl(ctrl_fd, DM_DEV_SUSPEND, dmi) < 0) {
        perror("DM_DEV_SUSPEND");
        return -1;
    }

    *out_dev = (dev_t)dmi->dev;
    return 0;
}

int main(int argc, char **argv) {
    int dry_run = 0;
    const char *super_path = "/dev/mmcblk0p44";

    if (argc >= 2 && strcmp(argv[1], "--dry-run") == 0) {
        dry_run = 1;
        if (argc >= 3) super_path = argv[2];
    } else if (argc >= 2) {
        super_path = argv[1];
    }

    int fd = open(super_path, O_RDONLY);
    if (fd < 0) {
        perror("open super");
        return 1;
    }

    uint32_t geom_magic = 0;
    if (pread(fd, &geom_magic, 4, 4096) != 4 || geom_magic != LP_METADATA_GEOMETRY_MAGIC) {
        fprintf(stderr, "Invalid lp geometry magic: 0x%08x\n", geom_magic);
        close(fd);
        return 1;
    }

    off_t hdr_off = 12288;
    struct LpMetadataHeader hdr;
    if (pread(fd, &hdr, sizeof(hdr), hdr_off) != sizeof(hdr) || hdr.magic != LP_METADATA_HEADER_MAGIC) {
        hdr_off = 8192;
        if (pread(fd, &hdr, sizeof(hdr), hdr_off) != sizeof(hdr) || hdr.magic != LP_METADATA_HEADER_MAGIC) {
            fprintf(stderr, "Invalid lp header magic\n");
            close(fd);
            return 1;
        }
    }

    uint8_t *tables = malloc(hdr.tables_size);
    if (!tables) {
        perror("malloc");
        close(fd);
        return 1;
    }
    if (pread(fd, tables, hdr.tables_size, hdr_off + hdr.header_size) != (ssize_t)hdr.tables_size) {
        perror("pread tables");
        free(tables);
        close(fd);
        return 1;
    }

    char dev_mm[64] = "259:12";
    struct stat st;
    if (!dry_run) {
        if (stat(super_path, &st) == 0 && S_ISBLK(st.st_mode)) {
            snprintf(dev_mm, sizeof(dev_mm), "%u:%u", major(st.st_rdev), minor(st.st_rdev));
        }
        mkdir("/dev/mapper", 0755);
        mkdir("/dev/block", 0755);
        mkdir("/dev/block/mapper", 0755);
    }

    int ctrl_fd = -1;
    if (!dry_run) {
        ctrl_fd = open("/dev/mapper/control", O_RDWR);
        if (ctrl_fd < 0) {
            perror("open /dev/mapper/control");
            free(tables);
            close(fd);
            return 1;
        }
    }

    for (uint32_t i = 0; i < hdr.partitions.num_entries; i++) {
        struct LpMetadataPartition *p = (struct LpMetadataPartition *)(
            tables + hdr.partitions.offset + i * hdr.partitions.entry_size);
        char name[37];
        memcpy(name, p->name, 36);
        name[36] = '\0';

        if (p->num_extents != 1) {
            fprintf(stderr, "Skipping %s (extents=%u)\n", name, p->num_extents);
            continue;
        }

        struct LpMetadataExtent *e = (struct LpMetadataExtent *)(
            tables + hdr.extents.offset + p->first_extent_index * hdr.extents.entry_size);
        if (e->target_type != LP_TARGET_TYPE_LINEAR) {
            fprintf(stderr, "Skipping %s (non-linear)\n", name);
            continue;
        }

        int ro = (p->attributes & LP_PARTITION_ATTR_READONLY) != 0;
        if (dry_run) {
            printf("%s: 0 %llu linear %s %llu (%s)\n",
                   name,
                   (unsigned long long)e->num_sectors,
                   dev_mm,
                   (unsigned long long)e->target_data,
                   ro ? "ro" : "rw");
        } else {
            dev_t dm_dev = 0;
            if (dm_create_linear(ctrl_fd, name, dev_mm, e->num_sectors, e->target_data, ro, &dm_dev) == 0) {
                char path1[128], path2[128];
                snprintf(path1, sizeof(path1), "/dev/mapper/%s", name);
                snprintf(path2, sizeof(path2), "/dev/block/mapper/%s", name);
                unlink(path1);
                unlink(path2);
                mknod(path1, S_IFBLK | 0600, dm_dev);
                mknod(path2, S_IFBLK | 0600, dm_dev);
                printf("dynparts: mapped %s -> %u:%u\n", name, major(dm_dev), minor(dm_dev));
            }
        }
    }

    if (ctrl_fd >= 0) close(ctrl_fd);
    free(tables);
    close(fd);
    return 0;
}
