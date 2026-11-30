# 01 — N40L capability envelope

Type: research
Status: resolved
Blocked by:

## Question

What can the N40L run acceptably on NixOS, and where is the cliff?

Cover at least: ZFS with 8 GB vs 16 GB (ARC cap), NFS/SMB throughput, borg
server plus prune/compact/check, rsyslog archive, rclone and restic, a
harmonia cache, Immich/Paperless app hosting (CPU, ML, OCR), Prometheus/Grafana,
light containers, power/heat/noise, and the SATA 3 Gb/s / 1 GbE ceilings.

Deliver a capability table with **comfortable / possible with caveats / avoid**
and the evidence behind each row. This is the reference for the role and
offload decisions.

## Answer

The N40L is a **storage/backup appliance, not a compute host**. Its 2-core
1.5 GHz Turion, 8–16 GB RAM and single 1 GbE link are ample for moving bytes and
for I/O-bound maintenance jobs; they are not ample for CPU-heavy applications.

### Comfortable

| Capability | Why |
|---|---|
| ZFS mirror or RAIDZ1 with a capped ARC | ZFS is happy on 8 GB with `zfs.zfs_arc_max` around 4 GB; 16 GB gives more cache headroom. Mirror is preferred over RAIDZ1 for rebuild cost. |
| NFS and SMB exports | 1 GbE tops out near 110 MB/s; real Samba throughput is reported around 60–70 MB/s on this class of hardware, which is fine for backups and media serving. |
| Borg server, prune, compact and check | I/O-bound, not CPU-bound. Run `borg check` off-hours; the 2 cores are enough, but it will take time on large repos. |
| rsyslog receiver and archive | Very light CPU; the real cost is disk I/O and retention. |
| rclone/restic and offsite sync | Network-bound; 1 GbE is the limit, not the CPU. |
| smartd, node_exporter, light containers | Negligible CPU/RAM; useful for monitoring and small helpers. |
| Power, heat and noise | Roughly 25–50 W depending on disks; passive CPU and two fans; suitable for a quiet home shelf. |

### Possible with caveats

| Capability | Caveat |
|---|---|
| Immich/Paperless **application** hosting | CPU, ML and OCR work is a poor fit. Keep the apps and databases on `woody`; the N40L should hold the bytes. |
| Harmonia cache | Serving a cache is plausible; **building** or being the primary binary cache is not. Disk and network are the limits. |
| Small Prometheus/Grafana | Possible for a tiny retention window, but not the primary monitoring host; keep the existing stack on `woody`. |
| 4-disk RAIDZ1 | Works, but rebuilds are slow and risky on this CPU; a mirror is the better default. RAIDZ expansion also reflows slowly. |
| 16 GB RAM | Community-proven with 2×8 GB DDR3 ECC UDIMM, but not HP-official. Test with a long memtest before trusting it; fall back to 2×4 GB. |
| USB UPS + NUT | Useful and low-cost, but deferred for the first milestone. |

### Avoid

| Capability | Why |
|---|---|
| Plex/Jellyfin transcoding | No GPU and a weak CPU; direct play only, and even that is better served elsewhere. |
| Minecraft/game servers | CPU-bound and latency-sensitive; the 1.5 GHz cores are the bottleneck. |
| Nix builder / CI runner | Too slow; it would not improve fleet build times. |
| VM host | Not enough cores or RAM; no virtualization role. |
| Large ML/OCR workloads | CPU-only and slow; keep them on `woody` or elsewhere. |
| Public-facing services | Not a hardened edge host; keep it on the LAN/mesh. |
| Primary binary cache | Disk and network are better used for backups and media. |
| 10 GbE | The PCIe slot could take a card, but the CPU, disks and switch do not justify it. |

**Evidence:** N40L platform specs (2× 1.5 GHz, 15 W, 8–16 GB DDR3 ECC, SATA
3 Gb/s, single 1 GbE, PCIe Gen2); community reports of ~60–70 MB/s Samba and no
transcoding headroom; ZFS ARC cap via `zfs.zfs_arc_max`; borg check/prune are
I/O-bound; the DS214 comparison shows why the N40L is the better storage host
even though it is not a compute host. This resolves the capability question and
confirms the role decision: **move bytes, not CPU work**.
