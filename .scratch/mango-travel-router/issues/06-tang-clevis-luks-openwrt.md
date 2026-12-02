# 06 — Tang + LUKS on OpenWrt/mipsel

Type: research
Status: resolved
Blocked by:

## Question

How do we implement the secrets vault on OpenWrt 25.12 without systemd?

- Is `cryptsetup` packaged for `mipsel_24kc`, and what is the RAM cost?
- Is `clevis` (or `jose`) packaged, or must a small Tang client be built?
- How is a LUKS key bound to a Tang server and unlocked only over WireGuard?
- How are the unlocked PSKs injected into `wpa_supplicant` and wiped on
  shutdown?
- Failure modes: Tang unreachable, clock skew, key rotation, lost device.
- Compare with a simpler custom `tang` + `cryptsetup` script if `clevis` is
  unavailable.

Write to `docs/wiki/` and link the pages from the `## Answer`. Do **not** edit
`index.md` or `log.md`; return the index entries instead.

## Comments

- 2026-12-02: Research subagent failed with "Free usage limit reached"; returned to the frontier. Re-dispatch when quota is available.

## Answer

> **Revised 2026-12-02:** Tang is reached directly over HTTPS/443, not only
> through WireGuard. See ticket 19. The packaging, PBKDF, clevis and PSK
> injection findings below stand; the reachability details reflect the revision.

**Packaging.** `cryptsetup 2.8.0-r1` **is** in the 25.12.6 `mipsel_24kc` feed
(285.6 KB apk, 624,640 B installed), built with
`--with-default-luks-format=LUKS2 --with-crypto_backend=kernel`; it pulls
**lvm2 (2.18 MB)** + `libdevmapper` (348 KB) + libblkid/libuuid/libpopt/libjson-c,
so the closure is ≈3.3 MB of flash, plus `kmod-dm` (91.8 KB) and
`kmod-crypto-xts/essiv/sha256/user` (≈32 KB). RAM: process RSS is unmeasured
(3–8 MB est.); the deterministic cost is the Argon2 memory stored in the
keyslot. Defaults are 1 GiB, but `pbkdf_adjusted_phys_memory_kb()` caps at
**half of RAM = 64 MiB** on this board — too much beside WiFi — so format with
`--pbkdf-memory 8192 --pbkdf-parallel 1 --pbkdf-force-iterations 4` (or PBKDF2),
which is exactly the "small embedded system" case the man page names.
(`sources/openwrt-25.12-cryptsetup-tang.md`, `sources/cryptsetup-luks2-pbkdf-memory.md`)

**Clevis/jose.** `jose 11-r6` (CLI) and `libjose` are packaged; **`clevis` is
not** in any 25.12/24.10/23.05 feed and has no Makefile in `openwrt/packages` at
`openwrt-25.12`; `luksmeta` is absent too. But the clevis Tang **pin is a
~300-line bash script using only `jose` + `curl`** (`/adv`, `/rec/<kid>`,
ECDH-ES/A256GCM, JWE header carries `kid`, `url`, `adv`). So a small client must
be built — and it is genuinely small: vendor the decrypt pin (or port to ash)
and replace `clevis-luks` with `clevis-decrypt-tang < vault.jwe | cryptsetup
open --key-file - /dev/sda2 vault`.
(`sources/tang-protocol-clevis-pins.md`,
`syntheses/tang-clevis-vs-custom-openwrt.md`)

**Binding and unlock.** LUKS2 keyslot 1 holds 32 random bytes wrapped by Tang
into `vault.jwe` (a bearer credential, may live on the card or in NOR); slot 0
is a printed recovery passphrase. Unlock directly over HTTPS/443 through a
reverse proxy with a valid certificate and a pinned `thp`; do not wait for
`wg0` or bind curl to an interface. Tang is stateless, anonymous and
unauthenticated, so anyone with the JWE and a path to Tang can unlock; the loss
response is disable Tang, then rotate and delete old keys.
(`concepts/luks-tang-unlock-flow.md`,
`syntheses/tang-reachability-options.md`)

**PSK injection and wiping.** After unlock, read the PSK map from the mounted
vault, render `option encryption 'psk2'` / `option key '…'` into
`/etc/config/wireless` and restart WiFi; this is only safe because ticket 02
chose a **tmpfs overlay** (stock jffs2 would put the PSK in NOR). `wpa_cli
set_network` is the fallback for a persistent-overlay image; never
`save_config`, never put the PSK in argv. Shutdown: stop travelmate → `wifi
down` → overwrite/`rm` rendered files → `cryptsetup close vault` (wipes the
dm-crypt key from kernel memory). No swap, no `zram-swap`; "wipe" means no disk
copy and no live process, not DRAM scrubbing.
(`concepts/wpa-supplicant-secret-handling.md`)

**Failure modes.** Tang unreachable/HTTPS down → retries then **setup AP**, vault
stays locked (fail-closed; the advertisement alone cannot decrypt). **Clock skew
is a non-issue** for the exchange — no `exp`/`iat` in `/adv`, `/rec` or the JWE
header — it only matters for apk/HTTPS and WPA-Enterprise certs. **Rotation:**
old keys hidden with a leading `.` still serve `/rec/<kid>`, so stored JWEs keep
working; deleting them breaks old bindings — re-bind first. **Lost device:**
disable Tang; the card alone is undecryptable, but `vault.jwe` is a bearer
credential, so rotate and delete the old keys if it may have leaked. **Card
lost/corrupt:** recovery passphrase slot + offline header backup, else setup AP
and manual PSK entry.
(`concepts/luks-tang-unlock-flow.md`)

**Versus a custom `tang`+`cryptsetup` script.** Full clevis is the wrong port (C
+ luksmeta absent). Recommended: vendored pin scripts (GPL-3.0) + a ~40-line
LUKS wrapper, or an ash rewrite to drop bash (0.69 MB); 1–2 days. A **JWE-only
variant** (no LUKS, ~0.9 MB, no Argon2/flash cost) is the fallback if the
3.3 MB closure or PBKDF memory blocks the 16 MB image, at the cost of the
encrypted log/backup volume ticket 14 asks for.

## Revision (2026-12-02)

Reachability is **direct HTTPS/443** (ticket 19). The "Binding and WG-only
unlock" paragraph is historical; do not implement the WG handshake gate or the
`if!wg0` binding. Tang sits behind an HTTPS reverse proxy with a valid
certificate and a pinned `thp`; `vault.jwe` is a bearer credential. Loss
response: disable Tang, then rotate and delete the old keys. Everything else in
the Answer stands.
