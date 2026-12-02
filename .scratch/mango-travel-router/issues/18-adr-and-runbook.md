# 18 — ADRs and runbook

Type: task
Status: open
Blocked by: 10

## Question

Record the decisions and the operating procedure:

- ADRs: OpenWrt-first with Liminix deferred; storage (read-only + tmpfs) and
  NOR-wear policy; secrets/unlock (LUKS + direct-HTTPS Tang, no PSK in NOR,
  `vault.jwe` as a bearer credential, disable/rotate on loss); bonding
  deferred behind the multipath research.
- Runbook: build/flash, TFTP recovery, serial console, add/remove a known
  network, rotate WG keys, rotate Tang keys, revoke a lost device (disable
  Tang, rotate and delete old keys), arm grey mode, read the flash counter and
  bad-block status.

Follow `docs/adr` conventions; docs are tracked normally, so commit them like
code (no `git add -f`).
