# 10 — Flash and hardware bring-up

Type: task
Status: open
Blocked by: 09, 12

## Question

Flash the PoC and record the baseline every later ticket depends on:

- boot log over the 3.3 V serial console, flash chip JEDEC ID, `mtdinfo`,
  free RAM/flash;
- `iw list` interface/channel limits, STA+AP association on one channel;
- `iperf3` client→internet: AP-only, AP+STA, AP+STA+WG (three numbers);
- power draw and boot time from power-on to hotspot;
- verify the tmpfs overlay survives reboot and the NOR write count stays flat.

Record the results in the ticket `## Answer` and link the raw logs.
