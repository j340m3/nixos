# 06 — Tang + LUKS on OpenWrt/mipsel

Type: research
Status: open
Blocked by:

## Question

How do we implement the secrets vault on OpenWrt 25.12 without systemd?

- Is `cryptsetup` packaged for `mipsel_24kc`, and what is the RAM cost?
- Is `clevis` (or `jose`) packaged, or must a small Tang client be built?
- How is a LUKS key bound to a Tang server and unlocked only over WireGuard?
- How are the unlocked PSKs injected into `wpa_supplicant` and wiped on
  shutdown?
- Failure modes: Tang unreachable, clock skew, key rotation, lost device.
- Compare with a simpler custom `tang` + `cryptsetup` script if `clevis` is
  unavailable.

Write to `docs/wiki/` and link the pages from the `## Answer`. Do **not** edit
`index.md` or `log.md`; return the index entries instead.

## Comments

- 2026-12-02: Research subagent failed with "Free usage limit reached"; returned to the frontier. Re-dispatch when quota is available.
