# 03 — Uplinks, bonding and hardware horizon

Type: grilling
Status: resolved
Blocked by:

## Question

Which uplinks does v1 support, is failover enough, and what is the path to
bonding and a second radio?

## Answer

**v1 uplinks:** WAN ethernet and the single 2.4 GHz radio as STA. The hotspot
runs on the same radio (same channel); accept the throughput penalty and measure
it. `mwan3` provides failover (ethernet > known WiFi > open WiFi); it does not
aggregate.

**Bonding:** MPTCP is not feasible here — the 25.12 kernel has
`# CONFIG_MPTCP is not set`, OMR rules out 16 MB/MIPS, and one radio cannot
present two simultaneous uplinks. "Bond every packet" therefore means a
**userspace multipath tunnel to a VPS** (OMR's `shadow`/`glorytun` model),
researched as ticket 07. DNS/ICMP tunnels are valid extra paths but run at
roughly 1–50 kbit/s with high latency: they buy reachability, not throughput.

**Hardware horizon:** a USB WiFi adapter with a powered hub is planned for v2,
not required by v1. The single USB port is taken by the card reader; phone
tethering or a YubiKey also needs a hub. USB bus power on this board is
marginal, so the hub must be powered.
