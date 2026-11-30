# 06 — Woody offload charter

Type: grilling
Status: resolved
Blocked by: 01

## Question

Which responsibilities move from `woody` to the N40L, and which stay?

Candidate moves: borg server, borg prune/compact/check, rclone/restic offsite,
rsyslog archive and rotation, NFS/SMB exports, SMART/scrub, restore drills,
log compression/analysis batches, and possibly the harmonia cache.

Candidate stays: artifact publisher and builds, Immich/Paperless app processes,
Prometheus/Grafana, mosquitto, postgres backup, interactive services.

Woody must also become a backup client of the N40L: every irreplaceable
service state and every real user's home is in scope, with explicit exclusions
and per-aspect backup paths. Exclude reproducible build artifacts/caches and
media that already lives on the N40L; that media is covered by the offsite
copy instead. Irreplaceable media (Immich originals, Paperless documents) is
in scope offsite; regenerable derivatives (thumbnails, transcodes, OCR/cache)
are not. Treat backup coverage as a property each aspect declares, not a
host-level afterthought.

Produce a keep/move/phase table with the reason, the dependency risk and the
acceptance test. The target is to free `woody` disk, I/O and background CPU
without making the NAS a new single point of failure for monitoring.

## Decisions so far

Borg endpoint (Q77 A): clients point directly at `borg@10.0.0.9:<host>`; the
N40L holds the repositories and runs `borg serve`/prune/compact/check. `woody`
stops running `borg-server`. Append-only client keys and per-host repository
names stay the same, so the cutover is per host.

Harmonia (Q78 A): keep harmonia cache serving on `woody` for the first
milestone; revisit moving serving later. The artifact publisher stays on woody.

| Responsibility | Keep / move | Phase | Reason and acceptance |
|---|---|---|---|
| Borg repository storage, `borg serve`, prune/compact/check | Move to N40L | 1 | Fixes the rclone-FUSE silent-fsync problem and frees woody disk/I/O. Acceptance: each host's `borg create` succeeds, `borg check` passes, a sample restore works. |
| rsyslog receiver and archive | Move to N40L | 1 | Writes directly into `rsyslog`, removing the woody-to-NFS hop. Acceptance: senders queue during an outage, logs reappear, rotation works. |
| NFS/SMB exports (Immich, Paperless, home) | Move to N40L | 1–2 | Data plane belongs on the storage host. Acceptance: LAN mounts read/write; mesh access remains restricted. |
| SMART, scrub, pool health | Move to N40L | 1 | Disks are local. Acceptance: smartd and scrub results reach Prometheus/Telegram. |
| Offsite snapshot + read-only export | Move to N40L | 1 | N40L creates the daily snapshot; the offsite box pulls it. Acceptance: offsite pull completes and a restore works. |
| Restore drills | Run from N40L / scratch target | 1 | File-level restores run on the N40L into a scratch dataset; service-level restores run on a disposable VM or woody. Acceptance: quarterly service restore and annual DR restore succeed. |
| Artifact publisher and builds | Stay on woody | — | CPU/disk-heavy and cache-coupled. |
| Immich/Paperless applications and databases | Stay on woody | — | CPU, ML and OCR work; N40L only holds bytes. |
| Prometheus/Grafana | Stay on woody | — | Monitoring must not depend on the storage host. |
| Mosquitto | Stay on woody | — | Light service, not storage-bound. |
| Postgres backup orchestration | Stay on woody | — | Databases are local; dumps feed the borg job. |
| Harmonia cache serving | Stay on woody | — | Q78 A; revisit later. |
| Log compression/analysis batches | Deferred | later | The N40L can run slow/cheap jobs over stored data, but not before the storage role is stable. rsyslog remains the system of record; the analysis layer is a separate later choice. Existing research recommends a small custom analyzer plus Alertmanager/Telegram, with Loki/Grafana as optional search. |
| Additional network folders | Deferred | later | Optional future `share` dataset. |

## Answer

The N40L is the **data plane**; woody remains the **application and build
host**. Borg repositories, rsyslog, NFS/SMB, SMART/scrub and the offsite
snapshot/export move to the N40L. The borg endpoint becomes
`borg@10.0.0.9:<host>` and woody stops running `borg-server`. Artifact builds,
Immich/Paperless, Prometheus/Grafana, mosquitto, postgres backup orchestration
and harmonia serving stay on woody for the first milestone. Log analysis is
deferred and is a separate layer from the rsyslog archive. Restore drills split:
file-level on the N40L into a scratch dataset, service-level on a disposable VM
or woody. Acceptance for the move is a successful `borg create` per host,
`borg check` passing, a sample restore, rsyslog continuity through a receiver
restart, LAN mounts working, and SMART/scrub results reaching monitoring.
