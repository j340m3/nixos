# 08 — Liminix parity and the GPL driver diff

Type: research
Status: open
Blocked by: 10

## Question

After the OpenWrt PoC, what would Liminix parity actually cost?

- Fetch GL.iNet's GPL kernel source for the Mango and diff its `mt76`/STA+AP
  patches against upstream and OpenWrt's patches; identify what is portable.
- Enumerate the missing Liminix services: `wpa_supplicant` client, WireGuard,
  DHCP-on-STA, portal hook, extroot/LUKS, generations/rollback.
- Estimate effort, and flag licensing/redistribution constraints on the vendor
  code.
- Recommend build-vs-stay, with the PoC measurements as the baseline.

Write to `docs/wiki/` and link from the `## Answer`. Do **not** edit `index.md`
or `log.md`; return the index entries instead.
