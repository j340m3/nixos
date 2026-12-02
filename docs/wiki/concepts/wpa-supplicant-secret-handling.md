# WiFi secret handling: injecting and wiping PSKs in wpa_supplicant

How the unlocked PSKs from the vault reach `wpa_supplicant` on OpenWrt 25.12,
and what "wiping" can actually mean. Context:
[LUKS + Tang unlock](luks-tang-unlock-flow.md). Facts about packages and boot
ordering are in
[OpenWrt 25.12 packages](../sources/openwrt-25.12-cryptsetup-tang.md).

## Two injection paths

### A. UCI + `wifi reload` (recommended)

OpenWrt's UCI `wifi-iface` takes the PSK as a plain field:

```
config wifi-iface
        option device 'radio0'
        option network 'wwan'
        option mode 'sta'
        option ssid 'HotelWiFi'
        option encryption 'psk2'
        option key 'the-passphrase-or-64-hex-psk'
```

`wifi` is the command that brings wireless interfaces up/down; OpenWrt's docs
state that a restart after a config change is done with `wifi` (newer releases
also provide `wifi reload`), and that restart regenerates the runtime
`wpa_supplicant` config from UCI **[measured: OpenWrt WiFi docs]**. So the vault
service renders `/etc/config/wireless` (PSK included) and restarts WiFi.

This is only safe because ticket 02 chose **read-only squashfs + tmpfs
overlay**: the rendered config lives in RAM and never reaches NOR. On stock
OpenWrt the overlay is persistent jffs2, and this path would put the PSK in
flash. Treat the tmpfs overlay as a **precondition** of the design; if the
image keeps a persistent overlay, use path B or a dedicated supplicant config
on `/run`.

### B. Runtime `wpa_cli` commands

`wpa_cli` can talk to a running supplicant and change a network at runtime:
`set_network <id> psk "<value>"`, `enable_network <id>`, `reconfigure`
(re-read the config file), `terminate`. The control socket is root-only by
default. Two hazards:

- `save_config` writes the changed network — including the PSK — back to the
  config file. Never call it.
- netifd/`wifi reload` regenerates the supplicant config, silently discarding
  runtime `set_network` changes. So runtime injection is only for a supplicant
  that OpenWrt is not managing (a custom `wpa_supplicant -c /run/…` instance).

Given the tmpfs overlay, path A is simpler and survives `wifi reload`; path B
is the fallback for a persistent-overlay image.

## Never on the command line

The PSK must not appear in argv: `/proc/<pid>/cmdline` is world-readable and
persists in logs/ps output. Read it from the vault file or stdin and write the
config with a shell builtin redirection. Avoid `uci set wireless.…key=…` with
the value inline for the same reason (argv is visible for the duration of the
call); write the file directly instead.

## What "wiped on shutdown" can and cannot guarantee

Guaranteed:

- `wifi down` stops `wpa_supplicant`; its heap copy of the PSK goes with the
  process. No swap by default on mt76x8 (`CONFIG_SWAP` unset, per
  [the travel-router stack](openwrt-travel-router-stack.md)), so no paging
  copy — provided `zram-swap` is not installed.
- `cryptsetup close vault` wipes the volume key from kernel memory
  **[measured: cryptsetup(8)]**; the plaintext vault pages are dropped with the
  mapping.
- tmpfs contents vanish on power loss; an explicit `rm` removes the rendered
  UCI file, and `dd if=/dev/urandom of=<file> …` before `rm` overwrites the
  RAM pages best-effort.

Not guaranteed:

- There is no `mlock`-style guarantee for busybox/wpa_supplicant; without swap
  it is moot, but it is not a formal guarantee.
- Copies in the page cache, shell history (avoid `set -x`), kernel logs, or
  core dumps are out of scope. Disable core dumps for the vault service.
- A warm reboot does not scrub DRAM. Cold-boot attacks are out of scope for
  this threat model, but "wipe" here means "no on-disk copy and no live
  process", not "DRAM physically erased".

## Ordering constraints

1. Vault unlock must precede travelmate's attempt at saved WPA2 networks,
   otherwise boot blocks on a PSK that is still locked.
2. A WiFi restart after rendering the config will also restart the *bootstrap*
   uplink if it is on the same radio (the Mango has one radio). On this board
   the bootstrap and target uplinks are sequential, not simultaneous: unlock
   over the bootstrap, then switch. Traffic needed after the switch (Tang
   re-probe) must tolerate the gap.
3. Shutdown: stop travelmate first (it may rewrite UCI), then `wifi down`, then
   wipe files, then `cryptsetup close`.
