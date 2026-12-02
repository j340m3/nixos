# WiFi AP + STA on a single radio (mt76 / MT7603)

Applies to any travel router with one 2.4 GHz radio: the device must be an AP
for your clients *and* a station on the hotel network at the same time.

## What the hardware allows

MT7603 (the MT7628's integrated radio, exposed by the `mt7603e` module) reports
in `iw list`:

```
valid interface combinations:
 * #{ managed, AP, mesh point, P2P-client, P2P-GO } <= 4,
   total <= 4, #channels <= 1, ...
```

Reading: up to four virtual interfaces of those types may coexist, but they must
all be on the **one** channel. So AP+STA is legal, and the STA's channel dictates
the AP's channel — the AP must follow the uplink (or be restarted when the
uplink moves). `#channels <= 1` is the hard constraint that no amount of
configuration removes.

## Consequences

- **Same channel** for AP and STA means the two roles share airtime. Every
  client frame and every uplink frame competes for the same 20/40 MHz channel;
  the AP+STA hop is store-and-forward, effectively halving throughput at best.
- **Scanning breaks the AP**: `iw scan` / travelmate's periodic scan takes the
  radio off-channel, so clients see latency spikes or disconnects. Travelmate
  keeps scans short and infrequent for this reason; `trm_proactive` (scan and
  switch to a better uplink) is off by default.
- **Beacon intervals must match** between AP and STA (`iw list` constraint); a
  hotel AP using a non-default beacon interval can prevent the local AP from
  starting until travelmate aligns it.
- **No 5 GHz fallback**: this board has one band, so "put the AP on the other
  radio" (travelmate's recommendation) is impossible; the cost is unavoidable.
- **Uplink quality is the ceiling**: hotel 2.4 GHz is usually the bottleneck
  long before the router's 100 Mbit ports or the CPU.

## What to measure

Because no source publishes a percentage penalty
([mt7628-throughput](../sources/mt7628-throughput.md) records the gap as an open
unknown), verify on-device:

1. `iw dev wlan0 station dump` on the AP side and `iw dev wlan1 link` on the STA
   side, with iperf3 between a client and a host behind the uplink;
2. repeat AP-only and STA-only for a baseline;
3. repeat through WireGuard to see the CPU term.

Expect roughly: AP-only ≈ 90–110 Mbit/s, AP+STA ≈ half of the uplink rate,
AP+STA+WG ≈ 15–25 Mbit/s.

## Alternatives

- **Ethernet uplink** (hotel room socket): removes the shared-radio problem
  entirely — WAN port is a separate 100 Mbit interface; strongly preferred when
  available.
- **USB tethering** (phone/LTE): a second interface, no radio contention, but it
  occupies the single USB port (competing with extroot) and needs RNDIS/cdc_ether
  kmods.
- **Two radios** (different hardware): travelmate's documented best practice.
