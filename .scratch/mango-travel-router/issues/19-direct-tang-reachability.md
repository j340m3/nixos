# 19 — Direct Tang reachability (revision of 02/06)

Type: grilling
Status: resolved
Blocked by:

## Question

Should Tang be reachable only through WireGuard, or directly over HTTPS? With
one device, what is the revocation story, and which alternatives stay in the
backlog?

## Answer

Decision 2026-12-02: **direct Tang over HTTPS/443**.

MITM is not the reason for WG: the JWE pins the advertisement (`kid`/`adv`) and
the unlock exchange is ECDH, so a network attacker can relay or block but cannot
derive the key. WG was for per-device revocation and keeping Tang off the public
internet. The Mango is the only Tang client, so a global disable is acceptable,
and direct Tang decouples unlock from WG: uplink → Tang → PSKs → WG for traffic.

Consequences:

- `vault.jwe` is a **bearer credential**; treat backups and copies as sensitive.
- Lost device: disable Tang immediately. Permanent revocation is key rotation
  plus deletion of the old keys before re-enabling Tang. A temporary disable is
  not revocation: the lost JWE becomes valid again when the same keys return.
- Tang runs behind an HTTPS reverse proxy on 443 with a valid certificate and a
  pinned `thp`; there is no WG gate.
- Archived: **WG-only** (per-device revocation, private Tang, WG-dependent
  bootstrap) and **hybrid WG + direct HTTPS with mTLS** (per-device revocation,
  more complexity). Details:
  `docs/wiki/syntheses/tang-reachability-options.md`.

The rest of ticket 02 stands (tmpfs, LUKS vault, no PSK in NOR, fail-closed
setup AP). Ticket 06's packaging/PBKDF/clevis findings stand; its WG-only unlock
paragraph is historical.
