---
title: Mesh identity conflicts — duplicate Nebula certs + stale endpoints network-wide
status: current (researched 2026-10-17)
sources: `nebula-readme-certv2`, `nebula-github-issues`, `nebula-defined-config`, `yggdrasil-docs`, repo incident evidence paths
---

# Synthesis: identity conflicts across the mesh

## Why duplication is possible at all
Nebula crypto only requires the cert chain to sign up to the trusted CA;
uniqueness is enforced at the **VPN IP** level inside the hostmap, not on
the cert name (`nebula-github-issues`, hostmap conflict errors
`ErrAlreadySeen`/`ErrExistingHostInfo`/`ErrLocalIndexCollision`). Upstream
DNS docs confirm: cert names are allowed to repeat; only the IP "MUST be
globally unique" (`nebula-defined-config`). So a cloned host that inherits
`nebula/self_crt`+`self_key` (sops paths
`secrets/hosts/<donor>/secrets.yaml`, module binding
`modules/nebula.nix:86-105`) flies under the CA: validated, name reused, IP
reused, no rejection event at connect time.

## Consequences network-wide
1. **Lighthouse hostmap churn**: two live endpoints claim one VPN IP; the
   lighthouse tracks **≤ 5 hostinfos per VPN IP** (`MaxHostInfosPerVpnIp`,
   `nebula-github-issues`) and answers queries with the most recent
   handshaker — flip-flopping tunnel targets for every peer that asks.
2. **DNS instability**: lighthouse DNS returns "non-stable answers" for
   duplicate names, i.e. whichever host last handshook
   (`nebula-defined-config`). Same story both paths.
3. **Handshake storms**: the loser of the race keeps re-handshaking; logs
   show `certName=<n> certVersion=<n> fingerprint=<hex>`
   `msg="Handshake message received"` from several `from=` addresses for the
   same cert (log anatomy: `nebula-readme-certv2`; observed same shape in
   the 2026-10-17 incident).
4. **Remote-index collisions + dead entries**: repeated handshakes to stale
   sources can raise "New host shadows existing host remoteIndex" warnings;
   cloned hosts can look like a moving-remote bug (cf. #1259's "rapid
   re-handshaking with an incorrect remote", `nebula-github-issues`).
5. **Tunnel state decay on the real host's peers**: when the donor goes
   offline, peers whose last-known-good remote was the donor show dead
   tunnel state (`state:dead`) until the lighthouse refreshes remotes —
   v1.11 made lighthouse updates immediate on reconnect
   (`nebula-readme-certv2` release note).
6. **Command-and-target confusion for operators**: anything that addresses
   hosts by mesh IP or hostname (ssh, remote-builder targets, DNS answers)
   can silently land on the wrong physical box — the cert chain stays
   cryptographically valid, so nothing errors; only the `from=` IP in the
   handshake log reveals it.

## Observed evidence (from the 2026-10-17 incident session, via operator
briefing — NOT stored in this repo; do not over-trust, re-verify live with
`journalctl -u nebula@mesh -S "<incident date>" | grep certName`)
- `certName=buzz ... coming from <wrong IP>` — the correct cert name for a
  mesh identity, arriving from the *cloned* host's routable address.
- `certName=buzz ... fingerprint=c98b363f...` — a single fingerprint
  (identifying the donor's keypair) associated with the wrong box.
- `state:dead` — tunnel-state indicator seen on peers after the donor box
  went offline and their hostmap remotes to "buzz" stopped answering.
These three strings are the documentation of record for the incident's
shape; the log sources themselves were ephemeral (journalctl + mesh peers),
not committed to the repo.

## Safe repair ordering (docs + script together)
1. **Stop the bleed**: power off / confine the cloned host first — every
   minute it stays up it answers tunnels that belong to the donor.
2. **Rotate the donor identity first** (`scripts/rotate-secrets.py
   nebula-cert buzz --ca-cert <ca.crt> --ca-key <ca.key>`): new fingerprint,
   same name/IP, restarts `nebula@mesh.service` on deploy
   (`modules/nebula.nix:87-105` restartUnits) — the clone's stolen copies
   of the old key material become worthless; only the real host can
   re-handshake.
3. **Fix any stale `endpoints` in `global/constants.nix`** — the manual
   roster is the single source of static-map / DNS targets; a moved WAN IP
   makes every static-host handshake float (session evidence: c98b363f
   handshake spam).
4. **Then restart/reconnect in this order**: lighthouses first (fresh
   hostmaps + DNS answers), then members, letting the donor's
   fingerprint be the only one seen by all peers; lingering `state:dead`
   entries flush on conntrack timeout or on next successful punch.
5. **Only then** reimage the clone with its OWN cert (rotate-secrets.py
   again with its own name/IP) and rejoin — never start the clone while its
   donor is live; the upstream DNS doc effectively sanctions duplicate-name
   non-determinism (`nebula-defined-config`).
6. Optional hardening: pin per-host fingerprints at
   handshakes with `nebula-cert list` fingerprints on the CA (trivially
   auditable from sops material), and consider `pki.blocklist` for any
   known-compromised fingerprint (`nebula-readme-certv2` config example).

## Why Yggdrasil damage is narrower but not zero
Nebula identity rides sops files the clone inherited wholesale; Yggdrasil
identity rides the persistent key node state (`persistentKeys = true`,
`/var/lib/yggdrasil` by the NixOS module). A full disk-dump clone can carry
that too — then the clone and donor fight over the same `200::/7` address,
and the `AllowedPublicKeys` pinning list (`concepts/yggdrasil-overlay.md`)
still accepts the key because the pubkey is in the roster. Repair analog:
rotate/re-harvest the clone's ygg identity (`yggdrasilctl getSelf` after
regenerating) and update `constants.host.*.ygg/yggPub`
(`concepts/yggdrasil-overlay.md`, `yggdrasil-docs`). If the clone showed
up *without* donor ygg state, the pin list simply never matched it — pinned
out rather than confused.
