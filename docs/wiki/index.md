# Wiki index

- [MPTCP CVEs 2025](sources/mptcp-cves-2025.md)
- [MPTCP defaults/check/disable](concepts/mptcp-defaults-check-disable.md)
- [MPTCP repo assessment](syntheses/mptcp-repo-assessment.md)

## Dendritic Pattern adoption (flake-parts)

Purpose: gathered knowledge for migrating the NixOS flake at the repo root to
the [Dendritic Pattern](https://github.com/mightyiam/dendritic) with
[flake-parts](https://flake.parts), per Doc-Steve's guide.

### Orientation

- The pattern in one line: *every Nix file (except `flake.nix`/entry points)
  is a top-level (flake-parts) module that implements one feature across all
  contexts; hosts/users/tools are features too; lower-level modules
  (NixOS/HM/darwin) are option values in the top-level config.* Sources:
  [dendritic-pattern](sources/dendritic-pattern.md) (canonical), FAQ in
  [doc-steve-guide](sources/doc-steve-guide.md).
- Framework: flake-parts provides `mkFlake`, `perSystem`/`systems`,
  `withSystem`, and the class-typed `flake.modules` option
  ([flake-parts](sources/flake-parts.md)).
- Auto-import: `import-tree` imports `.nix` files recursively and skips
  `/_`-prefixed paths ([import-tree](sources/import-tree.md)); optional
  `flake-file` regenerates flake.nix from per-feature input declarations —
  deep-dive in [flake-file](sources/flake-file.md)
  (`flakeModules.dendritic` internals, input syntax, regen loop, lockfile
  safety).

### Notes by task

- Writing features → [aspects](concepts/aspects.md) (8 aspect patterns with
  code sketches).
- Declaring hosts → [host-definition](concepts/host-definition.md) (the
  `mkNixos` + per-host `flake-parts.nix` + host-as-feature trio, plus
  mightyiam/infra and drupol/infra variants).
- Home-manager (embedded per-user, sharedModules, standalone) →
  [multi-context-home-manager](concepts/multi-context-home-manager.md).
- Planning THIS repo's migration →
  [migration-plan-notes](syntheses/migration-plan-notes.md) (mapping table of
  flake.nix/modules → dendritic targets, risks: aarch64 slinky, standalone HM
  pkg config, pre-commit, disko images, sops data dir, double imports).
- Settled plan (grilling 2026-10-21, ADR-0014) →
  [adopted-plan](syntheses/adopted-plan.md) (target tree, flake-file
  workflow, per-host conversion recipe).

### Sources

1. [mightyiam/dendritic](sources/dendritic-pattern.md) — canonical definition
   + anti-patterns.
2. [Doc-Steve guide](sources/doc-steve-guide.md) — Basics / Dendritic_Aspects
   / Comprehensive_Example / FAQ, example-repo findings.
3. [flake.parts](sources/flake-parts.md) — mkFlake, perSystem, systems,
   module arguments, flake.modules.
4. [import-tree](sources/import-tree.md) — upstream helper; local copy diff.
5. [flake-file](sources/flake-file.md) — denful/flake-file deep-dive: option
   schema (`flake-file.inputs.*`), `flakeModules.dendritic` internals,
   write-flake/check-flake-file loop, flake.lock non-invasiveness, Dendrix
   property list.

Glossary quick-link: repo-root [GLOSSARY.md](../../GLOSSARY.md) defines
Image, Installed footprint, Update independence (repo vocabulary, not wiki
vocabulary).

## Reticulum transport node research (pricklepants)

Research vault for running a well-connected, always-on Reticulum transport
node on a public VPS, applied to `pricklepants` (Ionos). Compiled 2026-10-19
against RNS 1.5.5 (installed) and 1.5.7 (latest). Research only — no Nix
configuration was modified.

### Bottom line

Enable transport, publish a discoverable `BackboneInterface` gateway on TCP,
keep discovery learning on but set `autoconnect_discovered_interfaces = 0`,
raise `required_discovery_value` from 1 to 16, and prune the 23 static peers
to 3–5 verified links. Full config in the
[synthesis](syntheses/pricklepants-transport-node.md).

### Questions and where they are answered

| # | Question | Short answer | Page |
|---|---|---|---|
| 1 | Enable transport on this host? | Yes — stationary, always-on, public IP, bandwidth-rich; that is the manual's profile. | [transport nodes](concepts/transport-nodes.md) |
| 2 | Discoverable vs discover, thresholds, autoconnect | Publish the listener; keep learning for visibility; value 16 (not 1); no autoconnect on a public hub. | [interface discovery](concepts/interface-discovery.md) |
| 3 | VPS caveats | Open the TCP port, no TLS, CPU cost of announce verification, `listen(1)` backlog, drop AutoInterface. | [public node operations](concepts/public-node-operations.md), [backbone interface](concepts/backbone-interface.md) |
| 4 | Topology and redundancy | Few strategically placed transport nodes; several redundant backbone links; simple topology. | [transport nodes](concepts/transport-nodes.md) |
| 5 | Etiquette and abuse | Announce-rate limits, stamp discipline, blackhole lists, IFAC only for closed networks. | [public node operations](concepts/public-node-operations.md) |
| 6 | Recommended `[reticulum]` settings | See the concrete block and rationale. | [synthesis](syntheses/pricklepants-transport-node.md) |

### Pages

Sources:

- [RNS 1.5.7 source](sources/rns-1.5.7-source.md) — PyPI sdist provenance,
  verified code facts with file:line, 1.5.5 → 1.5.7 delta.
- [Reticulum manual](sources/reticulum-manual.md) — official chapters, quotes,
  doc/code contradictions.
- [Community resources](sources/community-resources.md) — rns.recipes field
  reports, community wiki, directories.
- [Pricklepants config](sources/pricklepants-config.md) — current
  `reticulum.conf` and module firewall, read 2026-10-19.

Concepts:

- [Transport nodes](concepts/transport-nodes.md) — what `enable_transport`
  does, when (not) to use it, topology, capacity.
- [Interface discovery](concepts/interface-discovery.md) — publishing vs
  learning, stamps, autoconnect, version differences.
- [Backbone interface](concepts/backbone-interface.md) — listener/client
  config, gateway mode, fast flapping, `listen(1)` caveat.
- [Public node operations](concepts/public-node-operations.md) — firewall,
  load, abuse, privacy controls, monitoring, etiquette.

Synthesis:

- [Pricklepants as a public transport node](syntheses/pricklepants-transport-node.md)
  — recommended config, peer pruning, firewall changes, verification, version
  flags.

### Open uncertainties

- `discovery_stamp_value` default: manual says 14, code says 16 (changelog
  records the 1.4.0 change). Code treated as authoritative.
- 1.5.6/1.5.7 have no upstream changelog in the public mirror; differences
  were established by diffing 1.5.5 against the 1.5.7 sdist.
- The `listen(1)` backlog and single-thread announce verification are
  confirmed in code / one field report, but there is no official fix or
  guidance yet.
- IPv4/IPv6 binding behaviour of `listen_on = ::` is reported inconsistently
  by community sources.
- Live peer and directory availability was not verifiable:
  `directory.rns.recipes` returned no entries at capture time.

## rnsh security audit (2026-11-13)

Security-audit groundwork for "borg backup over RNS via rnsh" and the question
of switching away from the *archived* rnsh GitHub repos. Applies to woody's
`rnsh-nix` / `rnsh-borg` listeners and the shared instance.

**Bottom line:** no switch. The deployed rnsh is a Mark-Qvist rewrite bundled
in the `rns` package (RNS/Utilities/rnsh) — first-party and maintained; the
archived repos are the superseded acehoss original. `-C` hard-restricts
execution to the listener's fixed command, `-a` is cryptographic (LINKIDENTIFY
signature + hash-pinned key), and the server is authenticated by the link
proof. `rpc_key` protects only the shared instance's local control-plane RPC;
on Linux the actual channels are abstract sockets `@rns/default(+/rpc)` unless
`shared_instance_type = tcp` (configured ports inert). No CVEs for RNS/rnsh;
RNS Links give forward secrecy and initiator anonymity by construction.

- Questions/answers: [rnsh retirement audit](syntheses/rnsh-retirement-audit.md)
- Listener + `-a`/`-C` semantics with file:line:
  [rnsh listener security](concepts/rnsh-listener-security.md)
- Sources: [bundled rnsh vs archived repos](sources/rnsh-bundled-rnsh.md),
  [shared instance + rpc_key](sources/rns-shared-instance-rpc.md),
  [Rust implementations / rsReticulum](sources/rust-reticulum-implementations.md),
  [advisories + Link threat model](sources/rns-advisories-and-threat-model.md)
- Open item flagged for the host: confirm/decide the AF_UNIX-vs-TCP
  shared-instance binding (`shared_instance_type` unset on woody).

### Fixes implemented (2026-11-13, ADR-0017)

The adversarial audit of the borg-over-RNS machinery found six findings
(F1–F6); all were fixed and committed, eval-verified per host:

- F1 rnsh-borg scoped to pricklepants' repo only (`42f1e78`);
- F2 rpc_key now a random per-host sops secret rendered at boot, template +
  `/run/reticulum/config`, no secret in the store, fail-closed (`393341d`);
- F3 group split reticulum/rnsh-borg, identities isolated per listener
  (`530b98b`);
- F4 rnsh-nix allowlist = actual remote builders only (`f8bcfcc`);
- F5/F6 unprivileged sandboxed rnsd + hardened listeners
  (`fb33dd5`).

Accepted/deferred by owner: repos stay unencrypted until the NAS/offsite
(rclone crypt) leg; rsReticulum not adopted; `BORG_RSH` nebula rollback kept.
Decision record: [ADR-0017](../../docs/adr/0017-harden-borg-over-reticulum.md).
Deployment gate: every reticulum host needs `["rpc_key"]` in
`secrets/hosts/<host>/reticulum.yaml` before rebuild (fail-closed by design).

### Offline test harness (2026-11-27, ADR-0021)

The borg-over-RNS path now has an opt-in two-layer harness that needs no real
hosts: `just test-rns` runs the shim matrix plus two isolated `rnsd`
instances with the real patched `rnsh` and `borg` over loopback (accept,
append-only/restrict/forced-command/allowlist denies, interrupted-transfer and
listener-restart recovery, bounded no-route); `just test-rns-vm` boots the
real shared modules in two 512 MiB VMs with a synthetic sops fixture and an
explicit TCP RNS link. Only `checks.rns-static` is part of `just check`.

- Design, fixture, seams and rnsh gotchas:
  [RNS/borg offline test harness](concepts/rns-borg-test-harness.md)
- Decision record: [ADR-0021](../adr/0021-rns-borg-test-harness.md).
- Production seams: `services.reticulum.sshHosts` and
  `services.reticulum.rnshBorg.expectedDestination`; both keep today's
  defaults.

## Nix/NixOS recent developments (2024–2026)

Purpose: orientation on recent Nix/NixOS changes worth considering for a user.

### Pages

Sources:

- [NixOS 26.05 release notes](sources/nixos-26.05-release-notes.md) — initrd/systemd, system.nix, dbus-broker, container test backend, switch inhibitors, removals.
- [NixOS announcements](sources/nixos-announcements.md) — release timeline, governance, partnerships.

Concepts:

- [Nix/NixOS recent developments](concepts/nixos-recent-developments.md) — releases, technical changes, governance, user considerations.
- [sops-nix key sources](concepts/sops.md) — sops secret decryption key sources and the per-host configuration used by this repo's hosts (zurg fix: `services.openssh.generateHostKeys = true`).

## PHP php2shell exposure (CVE-2026-109618/109619)

Researched 2026-10-22, one day after the 2026-10-21 14:00 UTC security
release of PHP 8.2.35/8.3.36/8.4.27/8.5.12. Purpose: what the "php2shell" RCE
pair means for this repo, and which PHP it routines on.

### Orientation

- The pair: CVE-2026-109618 (OOM corruption → RCE) and CVE-2026-109619
  (stale global state → RCE), both pre-auth memory-safety bugs, CVSS 4.0 9.2;
  affected from PHP 5.4.0 through 8.5.11 (fixed versions are release-day
  points: 8.2.35/8.3.36/8.4.27/8.5.12). Facts, version table, exploitation
  timeline, IoCs and mitigations in
  [php2shell-advisory](sources/php2shell-advisory.md).
- Serving-mode risk (mod_php vs php-fpm/php-cgi/etc.) and the attack-path →
  config-lever mapping (memory_limit, session.upload_progress, fatal_error_backtraces)
  in [php-serving-modes-risk](concepts/php-serving-modes-risk.md).
- Repo exposure (re-checked 2026-11-19): one PHP service remains —
  **mrpotatohead runs nextcloud35**. Woody's zabbix74.web was retired in
  commit 1114a5a (2026-11-12). The root pin was moved to `nixos-unstable` @
  `04906337b6d53e8bb0eaf0470ae9f070a4d4eb55` (locked 2026-11-17) on
  2026-11-19; eval now resolves the pool to **php 8.4.27** (the fixed
  release). mrpotatohead picks it up on its next comin rebuild.
- Log horizon for attack review: 2026-10-17 (pre-disclosure in-the-wild attempt),
  full IoC list in the advisory page.

### Open uncertainties

- php82 8.2.35 backport to the 26.05 nixpkgs branch — unresolved as of
  2026-10-22.
- watchTowr's "no patches for PHP 5/7" vs php.net's source-only backports
  for 7.4/8.0/8.1 — both documented per sense in the advisory page
  contradiction block.
- FrankenPHP nixpkgs update PR #577351 open; irrelevant while this repo runs
  nginx+php-fpm only.

## Coral USB TPU for ML log analysis (2026-11-04)

Purpose: assess whether a Google Coral USB Accelerator (Edge TPU) can serve as the ML accelerator for automatic log analysis, what its ceiling is, and how hard it is to realize — on this NixOS repo in particular. Research only — no Nix code modified. Bottom line: feasible, but a poor fit (Coral = quantized vision CNNs; logs = text/tabular/time-series models on the host CPU); on NixOS there is no libedgetpu/pycoral packaging (nixpkgs#188719 unresolved since 2022).

### Pages

- [capability & mismatch analysis](concepts/coral-tpu-for-log-analysis.md) — Edge TPU capability vs log-analysis ML shapes, feasibility verdict, effort estimate.
- [synthesis answers](syntheses/coral-tpu-log-analysis.md) — direct answers to the three questions (can it be used / ceiling / difficulty).

### Sources

- [USB Accelerator specs](sources/coral-usb-accelerator.md) — coral.ai datasheet + Mouser mirror: 4 TOPS INT8, 2 TOPS/W, USB 3.0 Type-C, ~8 MB SRAM.
- [Edge TPU compiler & model requirements](sources/coral-edge-tpu-compiler.md) — coral.ai compiler/models-intro/tflite-python: INT8 quantization, supported op list, graph partitioning at unsupported ops, PyCoral delegate inference.
- [Performance limits](sources/coral-performance-limits.md) — official benchmark latency table (MobileNet v2 2.6 ms, SSD 7.2 ms, etc.), thermals, real-world PyCoral timings.
- [ML for log analysis](sources/ml-for-log-analysis.md) — arXiv 2308.08736 (Wu et al. 2024), Khan et al. 2024 (PMC11330418), Red Hat Cordon 2025: parse → embed → SVM/LSTM/Transformer models on host CPU.
- [Coral on NixOS](sources/coral-on-nixos.md) — nixpkgs#188719 (unresolved), pycoral version-matching, ecosystem maintenance risk.

### Open uncertainties

- No published evidence found of log-analysis models (LSTM/MLP over template counts) actually running on Edge TPU.
- NixOS runtime integration path unresolved (nixpkgs#188719); coral apt repo/libedgetpu build status on modern kernels unverified for this repo.
- Long-term support of the original Coral software stack is uncertain (EDGE AI wiki notes a "Coral is back"/Coralboard direction at Google I/O 2026).

## Artifact-first updates (2026-11-13)

Question: *"Some of my hosts have trouble rebuilding due to memory
pressure. What can we do to alleviate this without compromising on the
independence?"* Decision in
[ADR-0018](../../docs/adr/0018-artifact-first-updates.md): woody
pre-builds pricklepants/jessie/slinky closures and serves a manifest;
those hosts substitute + switch and keep the untouched local
eval-and-build path as the failure fallback (ADR-0000 bar). Slinky's
kernel reaches the harmonia cache as a byproduct; fleet builders
advertise `big-parallel` + aarch64.

### Pages

- [synthesis](syntheses/artifact-first-updates.md) — diagnosis
  (pricklepants/jessie eval bill, four reasons slinky's kernel was never
  cacheable), the publisher/client split, fallback mechanics, and the
  watch-list (windowed+uptime-aware auto-reboot follow-up, manifest
  carries no trust, woody disk guard).

## Unify-aspects dedupe migration (2026-11-04 → 2026-11-11)

Purpose: remove the copy-paste remaining above the ADR-0014 end state —
bootstrap split, vps-guest aspect, mesh-port collector, nebula lighthouse
flavor, xkb/basics fill-ins — under a strict zero-behavior-change rule
verified by per-host toplevel derivation-path equality. Decision recorded in
[ADR-0016](../../docs/adr/0016-unify-aspects-dedupe.md).

### Pages

- [synthesis](syntheses/unify-aspects.md) — commit map (c3aa130…c6a22db,
  net −740 lines), verification protocol, semantic-neutral delta ledger,
  preserved-drift list, deferred queue (user/credentials, flake.lib helpers).

### Conventions established

- Refactors are verified by `toplevel.drvPath` equality per host; every drv
  delta is explained to a single option and judged semantic-neutral before
  landing.
- Drift is preserved verbatim via explicit overrides, never silently unified
  by a dedupe commit.
- slinky (aarch64) used to be IFD-bound (oom-hardware `dtbs-filtered`) and
  was verified by targeted option evals only; since ADR-0019 (nixos-uconsole
  migration) it evaluates fully on x86_64 and is skipped by `just check`
  merely for the system mismatch.

## rclone Filen mount tuning (2026-11-18, rolled out 2026-11-19)

Purpose: review the option change in commit `c54af97` ("Performance tweaking on
the filen backend") on the nextcloud filen mount — what each knob does for the
`type = filen` backend, its default, and the expected impact. Verdict accepted;
the tuning is now a shared helper profile applied to **every Filen mount**.

**Bottom line:** rclone is **1.75.2** (nixpkgs rev `ac6b2166…`) with
filen-sdk-go v0.0.39; Filen moves data in fixed **1 MiB HTTP requests** and
prices every path lookup at one POST per segment. **Measured on `mrpotatohead`
(2026-11-19): one `/v3/…` API call costs ~190-215 ms of server-side work**, so
the cost of an operation is `requests × ~200 ms` and no bandwidth or rate-limit
knob matters (curl to the same host: RTT ~40 ms, TTFB 136 ms). The original
prediction — that removing `--tpslimit=16` was the dominant win — is
**retracted**: at ~200 ms per call a sequential mount runs at ~4 req/s and
never reaches the 16/s bucket. Also retracted: an early "deep-path metadata
-13%" reading, which cannot exist (the benchmark lists each directory once in a
fresh process, so `dir-cache-time`/`attr-timeout` cannot bind) — a 4-pass run
then measured the harness's noise floor at ~1.6x by comparing two profiles that
differ only in `--buffer-size`. Nothing regressed across 7 passes; the durable
wins are `--vfs-write-back=30s` (smaller unuploaded window) and explicit
`vfs-cache-max-size` per mount. Paperless (SFTP) uses `cacheMode = "writes"` for
**disk**, not latency: `full` streams into a sparse cache and would duplicate a
read-once PDF archive onto woody's root disk.

### Pages

- [Verdict synthesis](syntheses/filen-mount-tuning-change.md) — per-flag table
  with defaults, verdict and evidence strength, the rollout (profiles, per-mount
  overrides, cache caps), residual risks, ranked next steps.
- [Borg repository transport](concepts/borg-backup-transport.md) — why borg
  repos must not live on a FUSE mount (rclone's `fsync` is a success-returning
  no-op), migration order, NFS `nolock` caveat.
- [Request mechanics](concepts/rclone-filen-mount-tuning.md) — 1 MiB cost model,
  read path (sequential 1 MiB GETs, `--vfs-read-chunk-streams` is the only
  multiplier), write path (two upload paths, 16-way chunks ≥256Mi), why
  `--tpslimit` is global but never bound here, `writes` vs `full` cache modes,
  metadata cache levers.

### Sources

- [rclone 1.75.2 Filen backend](sources/rclone-1.75.2-filen.md) — version proof
  from the flake, flags, request-per-operation table, SDK v0.0.39 code facts,
  pacer/tpslimit wiring, capabilities (BLAKE3, server-side move, no copy).
- [mount/VFS flag defaults](sources/rclone-vfs-mount-flags.md) — defaults and
  semantics from binary + docs + source; `transfers` = writeback only;
  `args2env` is a mount-helper option; `daemon-wait=0` skips readiness wait.
- [Filen service](sources/filen-service.md) — API guide (1 MiB chunks, hosts,
  empty-file contradiction), no published rate limits, CLI politeness knobs,
  unhandled 429s, field reports (crypt 3 MiB/s, Quad9 DNS failure).

### Open uncertainties

- The harness has now been run (7 passes, 3 profiles) and set a **~1.6x noise
  floor** on this backend: most per-flag effects are below it and stay
  unmeasured. `--transfers` throughput is still unmeasured because
  `small-write-flush` never timed the upload (see the synthesis).
- Filen publishes no rate limits and rclone 1.75.2 has no status-aware 429
  handling, so the safe `transfers × upload_concurrency` product is unknown;
  watch logs for 429/"Cannot unmarshal" errors after deploy.
- The SFTP mounts were left alone except paperless, where `cacheMode` is now
  `writes`; their `tpslimit` is inert (HTTP-only flag) and dropping it is
  cosmetic.

## Captive portal circumvention (2026-11)

Purpose: how to get usable connectivity on a network that only lets you reach a
captive portal — DNS tunneling, resolver/hosts tricks, proxies and VPNs — and
how to express each of them as a NixOS module. Research only; the prototype is
parked at `modules/_parked/captive-portal.nix` (no host imports it) and the
feature intent lives in
[.scratch/captive-portal/spec.md](../../.scratch/captive-portal/spec.md).

### Pages

- [Captive portal circumvention](concepts/captive-portal-circumvention.md) —
  the strategy ladder (network state → DNS tunnel → resolver tricks → proxy →
  VPN), typical workflow, legal/security/reliability caveats.
- [DNS tunneling with iodine](concepts/dns-tunneling-iodine.md) — server-side
  subdomain delegation, client setup, performance and encryption caveats.
- [Hosts and dnsmasq tricks](concepts/hosts-dns-tricks.md) — `extraHosts`,
  `services.dnsmasq`, detection-endpoint overrides and split DNS.
- [VPN and proxy patterns](concepts/vpn-proxy-patterns.md) — WireGuard,
  OpenVPN, SSH SOCKS/HTTP proxies once a path exists.
- [NixOS module patterns](concepts/nixos-captive-portal-modules.md) —
  options/systemd/firewall/secrets structure for wrapping these tools.
- [Approach comparison](syntheses/captive-portal-bypass-comparison.md) —
  pros/cons table and the recommended client-side order.

### Sources

- [iodine](sources/iodine-dns-tunnel.md) — protocol, request types, `iodined`
  setup, performance notes.
- [dnsmasq](sources/dnsmasq.md) — forwarder/cache capabilities relevant to
  portal handling.
- [hosts file tricks](sources/hosts-file-tricks.md) — `networking.extraHosts`
  and detection-domain overrides.
- [VPN/proxy patterns](sources/vpn-proxy-captive-portal.md) — WireGuard,
  OpenVPN, SSH `-D`.
- [NixOS module patterns for networking](sources/nixos-module-patterns-networking.md)
  — option/systemd/firewall idioms with iodine/dnsmasq examples.

## Captive portal technique inventory (2026-12)

Purpose: implementation-oriented inventory of how portals are detected, how
their login flows work, and which tunnel transports survive on a filtered
network. Researched for the Mango travel router's boot-time login engine
(ticket 05, feeding ticket 13); complements the 2026-11 strategy ladder above.
Measured figures are kept separate from vendor claims.

### Concepts

- [Captive portal detection](concepts/captive-portal-detection.md) — CAPPORT
  (RFC 8908/8910), HTTP probe baselines, DNS-interception rules, port matrix and
  failure taxonomy.
- [Captive portal auth flows](concepts/captive-portal-auth-flows.md) — flow
  classes, classification recipe, form replay, NAT/MAC semantics, handoff and
  the never-automate list.
- [Tunnel transports](concepts/tunnel-transports.md) — DNS/ICMP/TCP/UDP/SSH
  inventory, throughput and MTU model, detectability, legal/automation policy.
- [iodine delegation and names](concepts/iodine-domain-delegation.md) — why
  the topdomain's length is upstream overhead, apex vs subdomain delegation,
  the `y0u.pw` plan, and the server-side 53/firewall/security checklist.

### Synthesis

- [Portal login engine inputs](syntheses/portal-login-engine-inputs.md) —
  state machine, classifier JSON contract, handler registry, time budgets and a
  fake-portal test matrix for ticket 13.

### Sources

- [RFC 8908/8910 CAPPORT](sources/rfc8908-8910-capport.md) — API fields,
  DHCP option 114 / DHCPv6 option 103 / RA option 37 discovery, TLS-validation
  constraint.
- [Portal detection probes](sources/portal-detection-probes.md) — measured
  probe bodies and status codes, Windows NCSI, NetworkManager, openNDS.
- [Portal auth flows](sources/portal-auth-flows.md) — openNDS/pfSense flow
  taxonomy, FAS, vouchers (with the single-use contradiction noted).
- [DNS tunnel tools](sources/dns-tunnel-tools.md) — iodine protocol and measured
  throughput, dnscat2, dns2tcp.
- [ICMP/UDP/TCP tunnels](sources/icmp-udp-tcp-tunnels.md) — ptunnel-ng, udp2raw,
  wstunnel, AmneziaWG, glorytun/OMR, SSH/CONNECT, MTU budget.

## Log analysis and store-and-forward (2026-11-04)

Purpose: choose a reporting/analysis layer for the existing rsyslog archive
without putting a search cluster on woody, and make the sender→woody path
survive sleeps, roaming and crashes. **Recommendation:** keep rsyslog as the
system of record, make sender queues durable, and put a small custom analyzer
in front of the archive; Loki/Grafana is an optional search layer, not the
reporting layer.

### Pages

- [Log analyzer stack choice](syntheses/log-analyzer-stack-choice.md) — the
  recommendation, per-candidate rejection, strongest counter-argument, phased
  rollout and decision gates.
- [Log analysis stacks](concepts/log-analysis-stacks.md) — comparison of Loki,
  Graylog, OpenObserve, OpenSearch+Vector and ClickHouse on reporting,
  reliability, footprint and retention.
- [Store-and-forward logging](concepts/store-and-forward-logging.md) —
  journald/rsyslog/Vector/Alloy queues and buffers, crash durability, and
  file-only sources.

### Sources

- [Loki retention/architecture](sources/loki-retention-architecture.md),
  [Alloy `loki.write`](sources/alloy-loki-write.md),
  [Graylog compatibility](sources/graylog-compatibility.md),
  [OpenObserve](sources/openobserve.md),
  [OpenSearch ISM](sources/opensearch-ism.md),
  [ClickHouse TTL](sources/clickhouse-ttl.md).
- [Vector buffering](sources/vector-buffering.md),
  [rsyslog queues](sources/rsyslog-queues.md),
  [systemd journald](sources/systemd-journald.md).
- [Prometheus Alertmanager](sources/prometheus-alertmanager.md),
  [Grafana alerting/reporting](sources/grafana-alerting-reporting.md),
  [NixOS logging modules](sources/nixos-logging-modules.md) (this repo +
  pinned nixpkgs).

## Woody quiet hours (2026-11-27)

Purpose: silence the living-room host without moving it or stalling fleet
updates. Decision in
[ADR-0022](../../docs/adr/0022-woody-quiet-hours.md), superseded by
[ADR-0023](../../docs/adr/0023-woody-always-capped.md) (always-on cap); the
firmware/thermal facts and module mechanics are in the
[synthesis](syntheses/woody-quiet-hours.md).

## GL-MT300N-V2 travel router: Liminix vs OpenWrt 25.12 (2026-12-02)

Purpose: decide the firmware and feature stack for a GL.iNet GL-MT300N-V2
"Mango" (MT7628NN 580 MHz, 128 MB RAM, 16 MB NOR, 1x USB 2.0, one 2.4 GHz
radio, no SD) as a battery travel router. Research only — no Nix code modified.

**Bottom line:** stock OpenWrt 25.12 + travelmate; Liminix is a viable Nix-built
AP image for this board but has no WiFi-client, WireGuard, portal or generation
machinery, and cannot update its kernel in place. MPTCP bonding is infeasible
(no kernel MPTCP in 25.12, OMR unsupported on mt76x8/16 MB, single radio).

### Questions and where they are answered

| # | Question | Short answer | Page |
|---|---|---|---|
| 1 | Liminix on this exact device | AP + USB storage work (kernel 5.15.137, mt7603e/mt7628_e2.bin); no STA, no WireGuard, no extroot, no image size published | [liminix-on-mt7628](concepts/liminix-on-mt7628.md) |
| 2 | Liminix as flake input / cross / CI / updates | No `flake.nix` (flake-compat or `perSystem` package); hours-long first cross build; Hydra job exists, no cache; `update.sh` has no generations and cannot replace the kernel | [liminix-glm300n-v2](sources/liminix-glm300n-v2.md) |
| 3 | OpenWrt 25.12 stack | travelmate 2.4.9 + mwan3 + optional extroot + WireGuard; apk not opkg; MPTCP absent | [openwrt-travel-router-stack](concepts/openwrt-travel-router-stack.md) |
| 4 | MPTCP end-to-end | Both ends need it; stock kernel has `# CONFIG_MPTCP is not set`; needs a VPS or a custom kernel | [mptcp-bonding-requirements](concepts/mptcp-bonding-requirements.md) |
| 5 | Throughput / STA+AP cost | WG 19.4–35 Mbit/s measured (45 claimed); AP+STA same channel, "noticeable" cost, unquantified | [mt7628-throughput](sources/mt7628-throughput.md) |
| 6 | Prior art | travelmate (best), OMR (architecture only), same-SoC field report, GL.iNet vendor fork | [mango-travel-router](syntheses/mango-travel-router.md) |

### Pages

- [Synthesis](syntheses/mango-travel-router.md) — six answers, hard blockers,
  recommendation, on-device verification plan.
- [PoC image](syntheses/mango-poc-image.md) — ticket 09: flake-built
  OpenWrt 25.12.6 sysupgrade, tmpfs overlay, package set, build and flash
  instructions.
- [Portal login engine inputs](syntheses/portal-login-engine-inputs.md) —
  ticket 05 inventory: detection, auth flows, tunnel transports and the
  boot-time state machine.
- [Liminix on MT7628](concepts/liminix-on-mt7628.md) — what works, what is
  missing, flake integration, update path.
- [OpenWrt travel-router stack](concepts/openwrt-travel-router-stack.md) —
  travelmate/mwan3/extroot/WG/DNS/MPTCP on mt76x8 with package sizes.
- [MPTCP bonding requirements](concepts/mptcp-bonding-requirements.md) —
  end-to-end conditions, kernel/flash/CPU budget, verdict.
- [WiFi AP+STA on one radio](concepts/wifi-sta-ap-single-radio.md) — mt76
  interface combinations, same-channel constraint, measurement plan.

Sources:

- [Liminix GL-MT300N-V2](sources/liminix-glm300n-v2.md) — device definition,
  kernel config, services, updater/levitate, CI.
- [OpenWrt 25.12 mt76x8](sources/openwrt-25.12-mt76x8.md) — DTS partitions,
  image size, package index, `CONFIG_MPTCP` off.
- [travelmate](sources/travelmate.md) — 2.4.9 README: options, `.login` scripts,
  VPN hook, single-radio warning.
- [OpenMPTCProuter](sources/openmptcprouter.md) — v0.65 architecture and
  maintainer statements on 16 MB / MIPS hardware.
- [MT7628 throughput](sources/mt7628-throughput.md) — wg-bench, field
  benchmarks, techdata.
- [TL-MR3020 v3 field report](sources/openwrt-mr3020-travel-router-fieldreport.md)
  — same-SoC extroot/WG/travelmate operational lessons.

### Tang + LUKS vault (ticket 06)

- [Tang reachability: direct HTTPS vs WireGuard](syntheses/tang-reachability-options.md)
  — why direct HTTPS won for v1, rotation/revocation runbook, archived WG-only
  and hybrid mTLS options.
- [Tang client options: clevis vs custom](syntheses/tang-clevis-vs-custom-openwrt.md)
  — five options, recommendation (vendor the pin scripts), effort and risks.
- [LUKS + Tang unlock on OpenWrt](concepts/luks-tang-unlock-flow.md) — keyslot
  layout, direct HTTPS/443 gating, boot order, RAM/flash budget, failure-mode
  table.
- [WiFi secret injection and wiping](concepts/wpa-supplicant-secret-handling.md)
  — UCI+wifi reload vs wpa_cli, tmpfs precondition, what "wipe" guarantees.
- [OpenWrt 25.12 cryptsetup/tang packages](sources/openwrt-25.12-cryptsetup-tang.md)
  — cryptsetup 2.8.0-r1 + lvm2 closure (apk sizes), jose 11 + CLI, tang 15
  server, kmods; no clevis/luksmeta; LUKS2 build config.
- [Tang protocol and clevis pins](sources/tang-protocol-clevis-pins.md) —
  stateless /adv + /rec/<kid>, ECDH-ES/A256GCM, JWE header fields, key
  rotation, pins are bash+jose+curl.
- [cryptsetup LUKS2 PBKDF memory](sources/cryptsetup-luks2-pbkdf-memory.md) —
  1 GiB argon2 default, 64 MiB cap on 128 MB, forced-cost recipe,
  close/luksSuspend wiping.

### Multipath tunnel track (ticket 07, post-v1)

- [Mango multipath tunnel](syntheses/mango-multipath-tunnel.md) — post-v1
  recommendation, x86 PoC topology/workload and four-part kill criterion.
- [Multipath uplink architectures](concepts/multipath-uplink-architectures.md)
  — the three designs compared on carriage (TCP/UDP/WireGuard), path health,
  reordering, server role and 580 MHz CPU budget.
- [mud/glorytun multipath tunnel](sources/mud-glorytun-multipath.md) — path
  state machine, weighted-random scheduler and measured rate/loss in `mud.c`,
  crypto, no reorder layer, OMR's two "glorytun" variants.
- [Kernel MPTCP + VPS TCP proxy](sources/mptcp-kernel-and-proxy.md) — TCP-only
  model, mainline scheduler reality, sysctl defaults, HAProxy
  `mptcp@`/`mptcpize`, custom-kernel and CVE cost.
- [Bonding over tun](sources/linux-bonding-over-tun.md) — which modes are
  usable, `balance-rr` reordering quote, carrier-only liveness via
  `TUNSETCARRIER`, missing far-end protocol.

### Open uncertainties

- Liminix image size for this device is unpublished; no measurement was made.
- The AP+STA throughput penalty on this radio is documented only qualitatively.
- Whether Liminix's 5.15 kernel can be swapped for the in-tree 25.12/6.12.113
  source set on this device is untested (works for `gl-mt300a`).
- The x86 multipath PoC and its kill criterion are unmeasured, so the Mango
  aggregate is unknown.
- The LUKS2 Argon2 cost and cryptsetup RSS on the Mango are unmeasured; the
  8 MiB recipe is derived from the 64 MiB cap.
- `vault.jwe` is a bearer credential once Tang is public; where it is stored
  and how backups are protected are still undecided.
- The HTTPS reverse-proxy hostname/certificate for Tang (pricklepants?) and
  whether 443 is free are unverified.

## Conventions

- Claims in concept/synthesis pages cite the source pages inline.
- Source pages carry the external URLs.
- Version-sensitive claims are marked; code wins over prose.
