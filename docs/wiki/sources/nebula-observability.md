# Source: Nebula observability surfaces — stats config, sshd debug commands

`status: current (researched 2026-10-18)`

- Upstream docs: nebula.defined.net `config/stats/` and `config/sshd/` —
  fetched.
- Upstream source: slackhq/nebula **v1.11.2 tarball** downloaded and grepped
  (`stats.go`, `message_metrics.go`, `hostmap.go`, `handshake_manager.go`, 
  `ssh.go`, `control.go`, `sshd/command.go`) — claims below cite those files
  from that tarball, not memory.
- Consumers: `concepts/decentralized-monitoring.md`,
  `syntheses/neglect-detection-options.md`, builds on
  `concepts/nebula-mesh.md`.

## Prometheus listener (docs, verified)

Config block (out of the box, no exporter binary needed):

```yaml
stats:
  type: prometheus
  listen: 127.0.0.1:8080   # or mesh IP:port
  path: /metrics
  interval: 10s
  message_metrics: false    # enable for handshake counters
  lighthouse_metrics: false # enable for lighthouse packet counters
```

Receivable through the repo's own `services.nebula.networks.mesh.settings`
freeform attr (`modules/nebula.nix:35-48` already uses `settings` for
cipher/punchy/dns).

## Metric names (source, v1.11.2 — and why per-host absence is NOT available)

- `message_metrics.go`: global (unlabeled) counters
  `messages.tx.handshake(_ixpsk0)`, `messages.rx.handshake`, 
  `messages.{rx,tx}.recv_error` (always emitted), `messages.%s.lighthouse`, 
  `messages.%s.close_tunnel`.
- `hostmap.go:382-385`: gauges `hostmap.main.hosts|indexes|remoteIndexes|
  relayIndexes` and `handshake_manager.go:617-618`
  `hostmap.pending.hosts|indexes`.
- `interface.go:508`: `certificate.ttl_seconds` gauge (cert-rotation hint!).
- `firewall.go:500`: `firewall.conntrack.count`.
- **No per-peer labels anywhere in the exposed set**: the lighthouse cannot
  say via prometheus "buzz made 3 handshakes" — only total counters. A
  delta of `messages.rx.handshake` ≥ N over a window proves *some*
  re-handshake happened mesh-wide (someone moved network), not per host.

## sshd debug console (docs + source, verified)

`sshd: { enabled, listen, host_key, authorized_users|trusted_cas }` — a
debug-SSH daemon inside nebula (port 22 forbidden; `127.0.0.1:2222` or a
mesh address). Password auth not supported (ed25519 keys / CA).

Commands registered (`ssh.go`, names greped):

- **`list-hostmap [-json|-pretty] -by-index`** — per-peer `ControlHostInfo`
  (`control.go:60-70`): `vpnAddrs`, `LocalIndex`, `RemoteIndex`, 
  `RemoteAddrs`, `Cert`, **`MessageCounter`** (uint64 — two samples Δ>0
  prove the tunnel is actually exchanging messages), `CurrentRemote`, 
  `CurrentRelaysThroughMe`.
- `list-pending-hostmap` — who is currently handshaking/retrying.
- `query-lighthouse <vpn address>` — asynchronous host query to the
  lighthouses from *any* member ("Only currently known udp addresses will
  be printed" — empty answer = the lighthouses have no fresh address for
  the target → target is dark).
- `print-tunnel`, `close-tunnel`, `change-remote`, `create-tunnel`,
  `print-cert/print-relays`, `device-info`, `reload`, log-level.

So a timer-script on any host can `ssh -o <nebula-sshd-scope> 10.0.0.1 -p 2222 list-hostmap
-json` / `query-lighthouse 10.0.0.5` and derive liveness of every mesh IP —
the lighthouse-observability "primitives" asked for in the research
question are real, but they are **the lighthouse's answer**, not its logs
(the handshake log-lines from `nebula-readme-certv2` remain the textual
route; see journald-anatomy in `concepts/nebula-mesh.md`).

## Absence-detection primitives (ranked by trustworthiness)

1. **Direct mesh ping (`ping -c1 10.0.0.x`)** — inbound ICMP from mesh CIDR
   is already allowed fleet-wide (`modules/nebula.nix` firewall block); no
   cooperation from the dead host.
2. **`query-lighthouse` / `list-hostmap` via nebula sshd** — reports the
   *mesh-controlled view* (lighthouse hostmap / tunnel counters), immune to
   "host answers ping but mesh userId wrong host" duplicates? No — it
   certifies after identity sanity (cert fingerprint in `Cert` field!):
   a clone-with-donor-certs incident would show the
   wrong fingerprint in `list-hostmap -json` — detection catalyst beyond
   plain ping.
3. **nebula /metrics** — aggregate only, per above, useful for grafana but
   not per-host absence.
