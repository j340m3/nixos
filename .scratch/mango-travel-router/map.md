# Mango travel router — wayfinder map

## Destination

A working, self-contained travel router built from this repo on the GL.iNet
GL-MT300N-V2 ("Mango"): powered from a battery bank in a backpack, it finds an
uplink (WAN ethernet or the 2.4 GHz radio as STA), handles a captive portal
under the chosen policy, brings up a WireGuard tunnel to the fleet, and serves a
hotspot that routes client traffic over that tunnel. It must survive power loss,
USB removal and a lost/stolen device without leaking the saved network
credentials.

OpenWrt 25.12 is the first runtime. Liminix is **postponed, not dropped**: a
parity track runs after the PoC has measured the real ceilings.

Reaching the end means the device is flashed, field-tested against the
acceptance ticket, and the runtime/secrets/storage decisions are recorded as
ADRs plus a recovery/operations runbook. Implementation is in scope: this map
carries `task` and `prototype` tickets, not only decisions.

## Notes

- Hardware: MT7628NN 580 MHz single-core MIPS, 128 MB RAM, 16 MB NOR, one
  2.4 GHz radio, 1x USB 2.0, 1 WAN + 1 LAN 100 Mbit, no microSD, U-Boot,
  `mipsel_24kc`. No TPM. The only USB port is shared by the card reader and any
  future tethering dongle/YubiKey.
- Research already in the vault:
  [synthesis](../../docs/wiki/syntheses/mango-travel-router.md),
  [OpenWrt stack](../../docs/wiki/concepts/openwrt-travel-router-stack.md),
  [Liminix on mt7628](../../docs/wiki/concepts/liminix-on-mt7628.md),
  [MPTCP requirements](../../docs/wiki/concepts/mptcp-bonding-requirements.md),
  [STA+AP single radio](../../docs/wiki/concepts/wifi-sta-ap-single-radio.md),
  [captive portal](../../docs/wiki/concepts/captive-portal-circumvention.md).
- Measured ceilings to design against: WireGuard 20–35 Mbit/s, AP+STA on one
  radio is same-channel with an unquantified penalty, MPTCP is compiled out of
  the 25.12 kernel and OMR rules out 16 MB/MIPS.
- Repo rules: `flake.nix` generated; `flake.lock` local; `.gitignore` and
  `docs/adr/**` protected. Docs are tracked normally: `docs/wiki`, `docs/adr`
  and `docs/superpowers` are not excluded, so commit them like code and do not
  use `git add -f`. Secrets live in sops and never in git or argv. Run
  `just check` for host evals and `just docs-check` after Markdown changes.
- Policy: the operator has prior permission on every network where permissive
  ("grey") mode is used. Grey mode is gated by the physical toggle and scoped by
  a per-SSID allowlist. No network PSK is ever stored in NOR. Tang is reached
  directly over HTTPS/443; the JWE is a bearer credential, so the loss response
  is disable Tang and rotate keys. WG-only and hybrid mTLS are archived in 19
  and the wiki.
- Skills for sessions: `research`, `grilling`, `domain-modeling`.

## Decisions so far

- [01 — Runtime and sequencing](issues/01-runtime-and-sequencing.md): ship
  OpenWrt 25.12 + travelmate first; Liminix parity is a deferred research track.
  The vendor "WiFi driver" is a kernel module, not a portable blob; the legal
  route is a diff of GL.iNet's GPL kernel source against upstream `mt76`.
- [02 — Storage, secrets and unlock](issues/02-storage-secrets-unlock.md):
  read-only squashfs + `tmpfs` overlay with the config baked into the image;
  NOR is written only by sysupgrade. The LUKS vault holding network PSKs lives
  on the USB card and is Tang-bound over HTTPS/443 (direct). WG keys may be
  obfuscated locally and are revoked on loss. No PSK in NOR, ever. Bootstrap is
  open network or ethernet → Tang unlock → inject PSKs → WG for traffic;
  otherwise setup AP.
- [03 — Uplinks, bonding and hardware horizon](issues/03-uplinks-bonding-hardware.md):
  v1 uplinks are WAN ethernet + one radio as STA (hotspot on the same channel);
  `mwan3` failover, not aggregation. "Bond everything" means a userspace
  multipath tunnel to a VPS, researched post-v1. A second radio is planned for
  v2, never required by v1.
- [04 — Fleet endpoints and grey mode](issues/04-fleet-endpoints-grey-mode.md):
  pricklepants is the WG hub and the likely rendezvous; buzz is down and
  excluded. Grey mode is the physical toggle: strict (per-SSID allowlist) vs
  permissive (any available), used only with prior permission.
- [05 — Captive-portal and tunnel-transport inventory](issues/05-captive-portal-technique-inventory.md):
  CAPPORT is authoritative when present but rare, so HTTP probes plus TLS
  validation classify the network; a 443 MITM with an unknown CA is hostile.
  Automate click-through/terms/voucher/stored credentials only; hand off
  JS/captcha/SSO/payment. Tunnels are opt-in: iodine is tens to hundreds of
  kbit/s and unencrypted.
- [06 — Tang + LUKS on OpenWrt/mipsel](issues/06-tang-clevis-luks-openwrt.md):
  cryptsetup 2.8.0, jose 11 and tang 15 are packaged for mipsel_24kc;
  clevis/luksmeta are not, so vendor the bash+jose Tang pin (~300 lines) or
  rewrite it in ash. LUKS2's default Argon2 is capped at 64 MiB on this board;
  force 8 MiB. Expose Tang directly over HTTPS/443 behind a reverse proxy with a
  valid certificate and pinned `thp`; there is no WG gate. The JWE is a bearer
  credential, so on loss disable Tang and rotate/delete the old keys. Inject
  PSKs into the tmpfs overlay and wipe on shutdown.
- [07 — Multipath tunnel architecture](issues/07-multipath-tunnel-architecture.md):
  only an OMR-style userspace IP tunnel (mud/glorytun) carries TCP, UDP and
  WireGuard over one uplink with per-path health; MPTCP + proxy is TCP-only and
  needs a custom kernel, and bonding over tun is rejected. On the 580 MHz Mango
  the encrypted-throughput ceiling (~19–35 Mbit/s) makes aggregation ≈ one
  path, so v1 stays failover and the track is gated on an x86 PoC with explicit
  kill criteria.
- [09 — Flake-built OpenWrt PoC image](issues/09-poc-image.md): the image is
  `packages.<system>.mango-image`, a fixed-output derivation over the pinned
  25.12.6 ImageBuilder, so the NAR hash pins the exact bytes. The tmpfs overlay
  is forced in preinit (`mount_root ram`) and by neutering `done`, so
  `rootfs_data`/jffs2 is never created. LuCI is dropped for size; the 7.63 MiB
  sysupgrade leaves ~8.4 MiB in the firmware partition. The AP is open and
  PoC-only until ticket 16 derives its key from the vault. Flashing and all
  on-device measurement belong to ticket 10.
- [11 — Fleet rendezvous](issues/11-fleet-rendezvous.md): the `mango` peer
  (10.66.66.13) is provisioned by `just wg add` (keys stay in sops, never in
  argv). Services are split so one failure does not take the bootstrap down:
  WireGuard hub stays pricklepants; Tang + its ACME vhost live on mrpotatohead
  (not the hub); the SSH/SOCKS 443 front is pricklepants (nginx stream, no-SNI
  → sshd:42069, TLS → the 442 vhost); iodine runs on jessie with the **apex**
  `y0u.pw` delegated by NS record to `ns1.kauderwels.ch` (an A record). The
  iodine tunnel is unencrypted, so only SSH/SOCKS crosses it.
- [19 — Direct Tang reachability](issues/19-direct-tang-reachability.md):
  Tang is reached directly over HTTPS/443, not only through WG. MITM was never
  the reason for WG; WG gave per-device revocation and kept Tang private. With
  one device, a global disable is acceptable, and direct unlock decouples boot
  from WG. `vault.jwe` is a bearer credential; the loss response is disable
  Tang, rotate and delete old keys. WG-only and hybrid mTLS are archived.

## Route

- **Foundations:** 12 (bench kit) remains; 11 (fleet rendezvous), 05
  (portal/transport inventory), 06 (Tang + LUKS on OpenWrt) and 19 (direct Tang
  reachability) are resolved.
- **PoC:** 09 builds the image (resolved), 10 flashes and measures.
- **Behaviour:** 13 (uplink/portal state machine), 14 (vault/unlock), 15
  (grey-mode toggle), 16 (hotspot/routing/kill-switch).
- **Exit:** 17 (acceptance field test), 18 (ADRs + runbook).
- **Deferred:** 08 (Liminix parity, blocked by the PoC), multipath bonding
  (07 resolved; the x86 PoC gates any Mango work), second radio/YubiKey via
  powered hub.

## Open inputs

Facts still to gather, not design decisions:

- ~~Whether the operator can delegate an NS subdomain for iodine (and to which
  host), and whether pricklepants can host the HTTPS reverse proxy for Tang,
  SSH:443 and iodine without conflicting with existing services; the Tang
  hostname/cert and whether 443 is free are unverified.~~ Resolved by ticket
  11: the operator owns `y0u.pw` and delegates its apex to jessie; Tang lives on
  mrpotatohead on 443, the SSH 443 front on pricklepants, iodine on jessie.
- Where `vault.jwe` lives (card vs NOR) and how its backups are protected now
  that it is a bearer credential.
- Flash chip part number/endurance and the real STA+AP throughput penalty from
  ticket 10.
- Whether the ~3.3 MB cryptsetup+lvm2 closure and the 8 MiB Argon2 recipe fit
  and perform on the Mango (tickets 10 and 14).
- Whether the x86 multipath PoC clears ticket 07's kill criterion before any
  Mango work.
- USB card-reader model, card capacity and power behaviour under load.
- Power-bank capacity and measured runtime.

## Backlog

Archived options, not current route:

- **WG-only Tang** — per-device revocation and Tang off the public internet;
  the JWE is harmless without WG. Bootstrap depends on WG reachability. See 19
  and the
  [reachability synthesis](../../docs/wiki/syntheses/tang-reachability-options.md).
- **Hybrid WG + direct HTTPS with mTLS** — WG-independent bootstrap plus
  per-device revocation; adds a client certificate and reverse-proxy mTLS. See
  19 and the
  [reachability synthesis](../../docs/wiki/syntheses/tang-reachability-options.md).

## Not yet specified

- Final runtime: OpenWrt vs Liminix. Depends on ticket 08's effort estimate and
  the PoC measurements; not decidable before then.
- How far portal automation goes: click-through/terms/voucher replay is
  tractable; JS/captcha/SSO may remain a manual setup-AP flow.
- Second-radio adapter choice and whether it earns its power/hub complexity
  (v2).
- YubiKey as an unlock factor via a powered hub (post-v1; the one-port limit is
  the constraint).
- Management plane: whether the device should expose SSH over WG, metrics, or
  remote logging, and to which fleet host.
- IPv6 on the hotspot: blocked, or tunneled if the VPS path supports it.

## Out of scope

- MPTCP or a custom kernel on the Mango for v1; only researched (07).
- A second radio or USB LTE dongle in v1; planned for v2.
- buzz as an endpoint while it is broken.
- Commercial VPN providers; the tunnel terminates in the fleet.
- Replacing the Mango with different hardware.
- Captive-portal *server* functionality for other clients.
- True zero-touch boot with secrets encrypted at rest and no hardware root of
  trust: impossible on this board; the setup-AP fallback is accepted.
