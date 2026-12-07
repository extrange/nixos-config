# Server

Some notes about my server configuration (as I'll be moving it to NixOS soon). After the migration, the information here can be removed once it is all in code.

Functions:

- Main storage (`/mnt/storage`)
- Run docker containers for my homelab
- Serve all the Windows Games/Utilities folders to Zephyr over SAMBA

## Drive configuration

Each volume/dataset may have:

- Snapshots
- Backups (6-monthly)
- Scrubs (monthly)

### ZFS

- Dataset properties:
  - `storage/data`: `compression=on` (lz4), `atime=on`, `relatime=on` (all inherited defaults)
  - `cctv/cctv`: `compression=zstd`, `atime=off`, `recordsize=1M`

| Pool    | Drives         | Scrub |
| ------- | -------------- | :---: |
| storage | 4x HDD, RAIDZ2 |  ✅   |
| cctv    | 1x HDD         |  ❌   |

| Dataset      | Snaps | Backup |
| ------------ | :---: | :----: |
| storage/data |  ✅   |   ✅   |
| cctv/cctv    |  ❌   |   ❌   |

_Note: RAIDZ [should not][raidz-database] be used with databases._

### Btrfs

Mount options: `noatime,compress=zstd`

| Volume | Drives             | Scrub |
| ------ | ------------------ | :---: |
| /      | 2x NVMe SSD, RAID1 |  ✅   |

| Subvolume      | Snaps |             Backup              |
| -------------- | :---: | :-----------------------------: |
| root           |  ✅   | ❌ (planned migration to NixOS) |
| server         |  ✅   |  ❌ (planned migration to ZFS)  |
| var/log        |       |                                 |
| var/lib/docker |       |                                 |
| nix            |       |                                 |

#### Direct writes and checksum errors

Btrfs has issues syncing the checksum with the written data when direct writes ([O_DIRECT]) are used. Some sources of direct writes are libvirt's `cache=none` and fio's `direct=1` flags.

For this reason, in libvirt, avoid using `cache=none` when writing to Btrfs.

Further reading:

- [Cache modes in libvirt]
- [Cache terminology]
- [Btrfs man pages on direct writes][btrfs-checksum]
- [Btrfs storage (Proxmox)][proxmox-btrfs]

## ZFS Backup + Scrub Commands

Import the archive pool first (`sudo zpool import archive`). These commands back up the server's snapshots and scrub the archive drive.

### Remote backup

Run this on another computer with the archive drive attached:

```bash
sudo bash -c "
  syncoid \
    --delete-target-snapshots \
    --sshkey ~/.ssh/id_ed25519 \
    server:storage/data archive/storage/data && \
  zpool scrub -w archive && \
  zpool status archive
"
```

### Local backup

If the archive drive is attached directly to the server, omit SSH and use the local dataset names:

```bash
sudo bash -c "
  syncoid \
    --delete-target-snapshots \
    storage/data archive/storage/data && \
  zpool scrub -w archive && \
  zpool status archive
"
```

The archive drive pool's root dataset is configured with `compression=zstd-3` and `atime=off`.

_Note: We don't preserve properties (`--preserve-properties`) because we don't want to preserve the `mountpoint` property._

[O_DIRECT]: https://man7.org/linux/man-pages/man2/open.2.html
[btrfs-checksum]: https://btrfs.readthedocs.io/en/latest/btrfs-man5.html#checksum-algorithms
[proxmox-btrfs]: https://pve.proxmox.com/wiki/Storage:_BTRFS
[raidz-database]: https://old.reddit.com/r/zfs/comments/shwtbm/deleted_by_user/hvda4wk/
[Cache modes in libvirt]: https://pve.proxmox.com/wiki/Performance_Tweaks#Disk_Cache
[Cache terminology]: https://forum.huawei.com/enterprise/intl/en/thread/differences-between-disk-cache-write-through-and-write-back/667215004455288832?blogId=667215004455288832
