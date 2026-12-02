# LUKS + Tang unlock on OpenWrt 25.12 (no systemd)

Design for the Mango secrets vault: a LUKS2 partition on the USB card whose
key is bound to a Tang server, reachable only through WireGuard, unlocked into
RAM during boot, and wiped on shutdown. Package facts:
[OpenWrt 25.12 packages](../sources/openwrt-25.12-cryptsetup-tang.md); protocol
and pin scripts: [Tang/clevis](../sources/tang-protocol-clevis-pins.md); PBKDF
and wiping: [cryptsetup 2.8](../sources/cryptsetup-luks2-pbkdf-memory.md).

Labels: **[measured]** = package index, source code or man page read directly;
**[inference]** = engineering judgement from those facts, not tested on the
device.

## 1. Is cryptsetup packaged for mipsel_24kc?

Yes **[measured]**: `cryptsetup 2.8.0-r1` is in the 25.12.6
`packages/mipsel_24kc/packages` feed (285.6 KB apk, 624,640 B installed),
built with `--with-default-luks-format=LUKS2 --with-crypto_backend=kernel`.
It hard-depends on **lvm2** (2.18 MB installed) and `libdevmapper`
(348 KB) — the package pulls ~3.3 MB of flash including kmods. Kernel side
needs `kmod-dm` (91.8 KB) plus `kmod-crypto-xts`, `kmod-crypto-essiv`,
`kmod-crypto-sha256`, `kmod-crypto-user` (18.2 KB), all present **[measured]**.

**RAM cost [inference]:** the process itself is small (installed 625 KB; 3–8 MB
RSS estimated, unmeasured). The only large, deterministic cost is the Argon2
memory parameter stored in the keyslot: defaults are capped at **64 MiB** (half
of 128 MB) by `pbkdf_adjusted_phys_memory_kb()` **[measured]**, which is too
much to run alongside WiFi. Format with `--pbkdf-memory 8192 --pbkdf-parallel 1
--pbkdf-force-iterations 4` (argon2id) or use PBKDF2. Then unlock costs ~8 MiB
plus libcryptsetup.

## 2. Is clevis (or jose) packaged?

- `jose 11-r6` + `libjose` — **yes** **[measured]**, CLI included.
- `clevis` — **no**, not in any 25.12.6 feed and no Makefile in
  `openwrt/packages` at `openwrt-25.12`; `luksmeta` is also absent
  **[measured]**.
- The clevis *Tang pin* is a bash script using only `jose` + `curl`
  **[measured]**, so a working client is achievable without clevis proper.
  See the comparison in
  [tang client options](../syntheses/tang-clevis-vs-custom-openwrt.md).

## 3. Key layout (two keyslots)

```
slot 0  recovery passphrase   printed, offline, high entropy     [never on device]
slot 1  32 random bytes       wrapped by Tang → vault.jwe file   [public ciphertext]
```

Format (one-off, on the router or a workstation with the same cryptsetup):

```
cryptsetup luksFormat --type luks2 --cipher aes-xts-plain64 --key-size 512 \
  --pbkdf argon2id --pbkdf-memory 8192 --pbkdf-parallel 1 \
  --pbkdf-force-iterations 4 /dev/sda2
cryptsetup luksAddKey --key-slot 0 --pbkdf pbkdf2 --iter-time 1000 /dev/sda2  # recovery
```

Then produce the JWE from the slot-1 key with the clevis *encrypt* pin
(`clevis encrypt tang '{"url":"http://<wg-ip>:9090","thp":"<pinned sig thumbprint>"}'`).
`vault.jwe` is not a secret: it is useless without a network path to Tang, so it
may live next to the LUKS header (plaintext partition on the card) or in NOR.
Keeping it in NOR is a deliberate convenience, not a PSK in flash
**[inference]**.

Unlock is then:

```
clevis-decrypt-tang < /etc/mango/vault.jwe | cryptsetup open --key-file - /dev/sda2 vault
```

`cryptsetup open --key-file -` reads the key from stdin; the pipe keeps it out
of argv and out of the filesystem.

## 4. Unlocking only over WireGuard

Three independent layers **[inference, from measured primitives]**:

1. **Server side:** Tang listens on 9090 and the fleet firewall accepts it only
   from the WireGuard zone; no WAN port-forward. Revoking the router's WG peer
   therefore removes Tang access — this is the revocation story.
2. **Client routing:** the Tang address is only reachable via the `wg0` route
   (no default-route fallback; verify with `ip route get <tang-ip>`).
3. **Socket binding:** call curl as `curl --interface if!wg0 …` so the request
   is bound to the interface even if a route to the address appears elsewhere.
   curl(1) documents `if!<name>` and fails with error 45 if the interface is
   absent, so a missing tunnel fails closed **[measured]**.

Gate the unlock on a fresh handshake rather than on `wg0` merely existing:
`wg show wg0 latest-handshakes` prints the epoch seconds of the last handshake
per peer (0 = never) **[measured, wg(8)]**. Require
`now - hs < 180` before attempting Tang, then retry the whole probe.

Boot order without systemd: procd has `START=` ordering but no dependency
graph; use a small init script plus `/etc/hotplug.d/iface/` on `wg0` `ifup`.
The vault service must run **before** travelmate tries saved WPA2 networks,
otherwise the first boot after power loss blocks on an unavailable PSK. Order:
bootstrap uplink → wg → vault → reconfigure WiFi → travelmate.

## 5. Injecting the PSKs and wiping them

After unlock, read `/vault/wifi.json` and render the UCI wireless config with
`option encryption 'psk2'` / `option key '<psk>'`, then `wifi reload`
(OpenWrt's `wifi` command (re)starts the interfaces; the UCI field names are
documented). With the read-only-squashfs + **tmpfs** overlay from ticket 02,
`/etc/config/wireless` is RAM-only and disappears on power loss. If the overlay
is *not* tmpfs (stock OpenWrt uses a persistent jffs2 overlay), this step would
write the PSK to NOR — a hard blocker, not a detail.

Wiping:

```
wifi down                     # kills wpa_supplicant, freeing its PSK copy
rm -f /tmp/etc/config/wireless /tmp/vault-wifi.json
cryptsetup close vault        # wipes the volume key from kernel memory [measured]
```

Best-effort overwrite of the rendered files before `rm` is possible on tmpfs but
buys little; the real guarantees are (a) tmpfs = RAM, (b) `cryptsetup close`
wipes the dm-crypt key, (c) no swap. Do **not** install `zram-swap` on this
device. Details and caveats: [WiFi secret handling](wpa-supplicant-secret-handling.md).

## 6. Failure modes

| failure | behaviour | mitigation |
|---|---|---|
| Tang unreachable (no bootstrap uplink, WG down, server down) | unlock fails; retry 3× with backoff; **start setup AP**, vault stays locked | fail-closed by design; cached advertisement cannot decrypt (server must participate) **[measured: protocol]** |
| Handshake stale / peer revoked | same as unreachable | check `latest-handshakes`; setup AP |
| Clock skew (no RTC, 1970 after power loss) | **no effect on the Tang exchange** — no timestamps in `/adv`/`/rec` or in the JWE header **[measured from protocol/scripts]**; `wg` replay protection uses a monotonic TAI64N counter, not wall time **[inference]** | clock only matters for `apk`/HTTPS and WPA-Enterprise certificates |
| Tang key rotation | old keys hidden with a leading `.` still answer `/rec/<kid>`; new bindings use new keys **[measured]**; deleting old keys breaks stored JWEs | keep old keys for the fleet's lifetime; re-bind (re-encrypt `vault.jwe` + `luksChangeKey`) before deletion |
| Lost/stolen device | WG peer revocation removes Tang reachability; the card alone is undecryptable **[inference from Tang's trust model]** | revoke peer; if the JWE may have leaked, rotate Tang keys and re-bind every device |
| Card absent / corrupt | vault cannot be mounted | recovery passphrase (slot 0) + offline LUKS header backup; otherwise setup AP and re-enter PSKs manually |
| Bad `vault.jwe` (restored from old card) | `jose jwe dec` fails or Tang `/rec` 404s | keep header+JWE backups paired; test restore |

Note the asymmetry: Tang cannot distinguish devices, so **network reachability
is the whole authorization model**. Everything else (peer revocation, firewall,
route pinning) exists to make that reachability revocable.

## 7. Footprint summary (measured package sizes, estimated RAM)

| item | flash | RAM at unlock |
|---|---|---|
| cryptsetup + lvm2 + libdevmapper | ~3.15 MB | 3–8 MB (est.) |
| jose + libjose + curl + libcurl | ~0.2 MB (libcurl 0.47 MB) | ~2 MB (est.) |
| bash (if pins are not ported) | 0.69 MB | ~2 MB (est.) |
| kmods (dm, xts, essiv, sha256, crypto-user) | ~0.12 MB | kernel |
| Argon2 keyslot | — | **8 MiB forced** (64 MiB if defaulted) |

Fits the ~9 MiB free flash on the 16 MB NOR, but it is the single biggest
package decision on this board; the "JWE only, no LUKS" variant in the
[synthesis](../syntheses/tang-clevis-vs-custom-openwrt.md) avoids all of it.
