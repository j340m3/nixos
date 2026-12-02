# 18 — ADRs and runbook

Type: task
Status: open
Blocked by: 10

## Question

Record the decisions and the operating procedure:

- ADRs: OpenWrt-first with Liminix deferred; storage (read-only + tmpfs) and
  NOR-wear policy; secrets/unlock (LUKS + WG-only Tang, no PSK in NOR); bonding
  deferred behind the multipath research.
- Runbook: build/flash, TFTP recovery, serial console, add/remove a known
  network, rotate WG keys, revoke a lost device, arm grey mode, read the flash
  counter and bad-block status.

Follow `docs/adr` conventions; use `git add -f` for doc files because
`docs/adr` and `docs/wiki` are in `.git/info/exclude`.
