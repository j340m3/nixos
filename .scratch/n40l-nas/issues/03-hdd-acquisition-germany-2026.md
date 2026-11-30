# 03 — HDD acquisition in Germany, late 2026

Type: research
Status: resolved
Blocked by:

## Question

What is the best bang-for-buck way to acquire 8–16 TB usable in Germany right
now, without buying SMR or junk?

## Answer

### Market snapshot (price-comparison data, 2026-11-30)

| Option | Example | Approx. €/TB | Verdict |
|---|---|---|---|
| New 8 TB NAS CMR | Toshiba N300 bulk ~€327; Seagate IronWolf ~€342; WD Red Plus ~€367 | €41–46 | Safe, warranty, quiet; expensive |
| External 8 TB CMR, shucked | WD Elements / Easystore ~€220–270 | €27–34 | Best €/TB today; shucking voids warranty, may need 3.3 V pin fix |
| Recertified enterprise 8 TB CMR | HGST He8 ~€280; Seagate Exos 7E8 ~€160 when in stock; Serverschmiede Exos ~€382 | €20–35 | Best if in stock; louder/hotter; seller warranty |
| New 8 TB desktop SMR | Seagate BarraCuda ST8000DM004 ~€238–280 | €30–35 | Avoid for ZFS |
| Used 4–8 TB | eBay / Kleinanzeigen | €10–25 | Only with SMART proof; cold spare at best |
| New/used 2 TB | — | poor | Avoid; old, slow, poor €/TB |

The market is elevated compared with the April 2026 external-drive deals
(~€18/TB). Do not plan on those returning soon; set alerts and buy in stages
rather than waiting for a bottom.

### Recommended strategy

1. **Verify the N40L BIOS first.** If it lacks the >2 TB mod, either install the
   community modded BIOS or put the data disks on a PCIe SATA/HBA card
   (ASM1166-class 2–6 port card, or an LSI 9211-8i in IT mode) and keep the boot
   SSD on the onboard ports. Budget €30–50 for the card.
2. **Buy CMR, not SMR.** For a ZFS mirror, the WD Elements/Easystore 8 TB
   white-label drives are usually CMR and are the cheapest realistic option at
   ~€27–34/TB. Recertified HGST/Exos CMR at ≤€250 is the better warranty buy.
3. **Start with two 8 TB drives in a mirror**, not four small drives. Two free
   bays remain for a second mirror later; 4-disk RAIDZ1 on this CPU is a slower,
   riskier rebuild and harder to expand.
4. **Set price alerts** at Geizhals, idealo, billiger.de, MyDealz and eBay:
   target ≤€25/TB for external CMR, ≤€20/TB for recertified enterprise. Buy two
   now and two when the media migration needs them.
5. **Burn in every drive before trusting it:** `smartctl -x`, `smartctl -t long`,
   `badblocks -wsv` (days on 8 TB), then a ZFS scrub. Label the drives and keep
   the SMART reports.
6. **Boot device:** a 120–240 GB SATA SSD in the optical bay; keep the four
   bays for data. A 2.5" SSD needs a small adapter or bracket.
7. **RAM:** 2× 8 GB DDR3 ECC UDIMM (16 GB total) if the board is stable with
   it; 2× 4 GB is the safe fallback. ZFS ARC should be capped around 4 GB on
   8 GB, higher on 16 GB.
8. **Do not** run the pool permanently from USB enclosures, hardware RAID, or
   SMR drives.

### Three BOMs

- **Lean (fleet-critical only):** 2× 4 TB CMR recertified mirror (~€120–200),
  16 GB ECC (~€40), 120 GB SSD (~€25), optional HBA (~€30) → ~€200–300,
  4 TB usable.
- **Recommended:** 2× 8 TB CMR shucked mirror (~€480–540), 16 GB ECC (~€40),
  120–240 GB SSD (~€25), small UPS (~€70) → ~€615–675, 8 TB usable, two bays
  free.
- **Capacity-first:** 4× 8 TB recertified CMR RAIDZ1 (~€640–1000), HBA, 16 GB,
  SSD, UPS → ~€815–1075, 24 TB usable, but a 4-disk rebuild on the N40L is slow
  and a second disk failure during rebuild loses the pool.

If the Synology's disks are healthy and the Synology stays local, reusing them
is the cheapest option, but it conflicts with moving the Synology offsite.

### German sources worth watching

Serverschmiede, recertified.de, ITSCO, ServerShop24, eBay (recertified with
warranty), MediaMarkt/Saturn (WD Elements/Easystore deals), reichelt, Alternate,
Cyberport, Jacob. Avoid marketplace sellers with no SMART history or warranty.
