# 01 — Runtime and sequencing

Type: grilling
Status: resolved
Blocked by:

## Question

Which runtime ships first, and what happens to the Liminix ambition?

## Answer

**OpenWrt 25.12 + travelmate ships first.** Liminix is postponed, not dropped;
a parity track runs after the PoC has measured the real ceilings.

The premise that the stock image contains a portable WiFi driver is wrong: the
firmware blob (`mt7628_e2.bin`) is already shared by OpenWrt and Liminix, and
the proprietary part is a kernel module compiled against GL.iNet's kernel ABI —
it cannot be lifted into a 6.12 kernel. The tractable route is GL.iNet's **GPL
kernel source release**: diff its `mt76`/STA+AP patches against upstream and
cherry-pick what is portable. That is ticket 08, and it is blocked by the PoC so
it starts with a measured baseline.

OpenWrt's `mt76` is the same driver Liminix would use, so the PoC also tells us
whether the driver is the bottleneck at all.
