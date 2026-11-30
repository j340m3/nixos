# 05 — Network and offsite topology

Type: grilling
Status: resolved
Blocked by: 02, 08

## Question

How does the N40L sit on the home LAN and the Nebula mesh, and how does it
reach the offsite box?

Decided already: host name `bullseye`, mesh IP `10.0.0.9`, LAN address reserved
on the FRITZ!Box. Guests connect via guest Wi-Fi only; stock FRITZ!OS guest
isolation is accepted and no managed switch or extra firewall is added. The
offsite leg is pull: the DS214 (minimal Debian + rsync, Q100 B) joins Nebula as
a normal member with static mesh IP `10.0.0.12` (Q103 A), mounts read-only NFS
ZFS snapshots, and mirrors the selected datasets with `rsync --link-dest`
(Q97 A). The N40L exports read-only NFS only to `10.0.0.12`. No borg runs on the
DS214; that supersedes the earlier borg-create wording. The N40L holds no
offsite credentials. Do not convert the host-to-N40L jobs to pull. The offsite copy is
irreplaceable data only, not the whole dataset. Management is SSH from `woody`
and `lenny` plus the LAN; NFS/SMB are LAN-only, borg is over the mesh, and a host
firewall backs the allowlist (Q57 A). Monitoring is node_exporter, smartd, ZFS
health/capacity/scrub, borg failures, borg check results and UPS status to
Prometheus/Grafana/Telegram (Q55 A; UPS deferred by Q56).

**Firewall/export allowlist (Q109 A):** SSH and borg share `42069` from the LAN
plus the known borg client mesh IPs; there is no borg port `22` (`22` is
endlessh). NFS `2049` is open to the LAN plus **only** `10.0.0.12`, the DS214 —
a single-host rule, not the whole mesh. SMB `445` is LAN-only; node_exporter
`9100` is scraped from `woody`; rsyslog `514` is open to the LAN and mesh. The
`borg` user remains constrained by the forced append-only `borg serve` command.

Still to decide: sops keys for borg/SFTP/SMB, and the offsite bandwidth budget.
The DS214 mesh identity (`10.0.0.12`) and the read-only NFS export restricted to
it are settled by Q103 A. Remote reboot is Q106 C: rely on the relatives. WOL
does not cross Nebula/WAN — it is a Layer-2 broadcast — so it is not a remote
recovery mechanism without an always-on device on the relatives' LAN. The
initial seed is Q82 A: seed locally over the LAN before moving the DS214.

Offsite transport is Nebula for the rsync leg (Q103 A), replaceable later by
borg-over-RNS. Sops keys and the upload budget are implementation inputs.

## Answer

`bullseye` is `10.0.0.9`; DS214 is `10.0.0.12`. SSH/borg use `42069` from LAN
and known client mesh IPs; NFS `2049` is LAN plus only `10.0.0.12`; SMB `445`
LAN only; node_exporter `9100` from woody; rsyslog `514` LAN+mesh. Offsite is a
read-only NFS pull over Nebula. See [spec.md](../spec.md) §5.6/§7 and tickets
09/16.
