# 12 — Bench kit and recovery path

Type: task
Status: open
Blocked by:

## Question

Assemble and verify the bench kit before flashing:

- 3.3 V USB-TTL serial adapter wired to the Mango's UART (115200 8N1);
- powered USB hub (card reader now; YubiKey/tethering later) — bus power on the
  Mango is marginal;
- TFTP recovery server and a known-good OpenWrt recovery image;
- a documented recovery drill: serial access, TFTP flash, restore the PoC.

Record wiring, commands and the drill in the runbook.
