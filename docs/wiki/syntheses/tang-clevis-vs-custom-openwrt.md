# Tang client options on OpenWrt 25.12: clevis vs a custom jose script

Answers "must a small Tang client be built?" for the Mango vault. Evidence:
[OpenWrt 25.12 packages](../sources/openwrt-25.12-cryptsetup-tang.md) (what is
packaged) and [Tang protocol / clevis pins](../sources/tang-protocol-clevis-pins.md)
(what the client must do). Design context:
[LUKS + Tang unlock](../concepts/luks-tang-unlock-flow.md).

## Bottom line

**Yes, a small client must be built — but it is small.** `clevis` and `luksmeta`
are not packaged for `mipsel_24kc`; `jose` (with CLI) and `cryptsetup` are.
The clevis Tang pin is already a ~300-line bash script that only calls `jose`
and `curl`, so the cheapest correct path is:

> vendor `clevis-{encrypt,decrypt}-tang` (GPL-3.0-or-later) or rewrite the
> decrypt half in busybox `ash`, and replace `clevis-luks` with ~40 lines of
> `cryptsetup open --key-file -`.

Ship only the decrypt script on the router; run the encrypt half once on a
workstation when provisioning the card.

## Options compared

| option | flash | RAM | code to write | risk | verdict |
|---|---|---|---|---|---|
| **Port full clevis** (C + `clevis-luks`) | clevis source + luksmeta + systemd-ish expectations | — | Makefile, LUKS2 token or luksmeta integration | `luksmeta` absent; apk packaging from scratch; clevis' LUKS layer is the hardest part for the least value | **no** |
| **Vendor the two Tang pin scripts** + own LUKS wrapper | cryptsetup closure ~3.15 MB + jose/curl ~0.7 MB + bash 0.69 MB | ~10–15 MB (est.) + 8 MiB Argon2 | ~40 lines shell; keep pins verbatim | GPL-3.0 vendoring; bash on the image; pin upstream drift | **recommended** |
| **Reimplement the pin in ash/ucode** against `jose` | same minus bash (saves 0.69 MB) | similar | ~120–200 lines, ECDH + JWE plumbing | easy to get JWE/`kid` details wrong; needs test vectors | good second step |
| **JWE only, no LUKS** (Tang-encrypted PSK blob at `/etc/mango/secrets.jwe`, decrypt to tmpfs) | jose + curl only (~0.9 MB), no dm-crypt/lvm2, no kmods | ~2 MB, no Argon2 | the same decrypt script | no encrypted volume for logs/backups; ticket 14 asks for LUKS | fallback if flash or PBKDF is a blocker |
| **Run Tang client on another device** (e.g. phone/laptop unlocks and hands PSK over) | none | — | separate tooling | defeats unattended boot | no |

## Why full clevis is the wrong port

- `clevis` is not in any 25.12/24.10/23.05 feed, and `luksmeta` — which clevis
  uses to store the JWE in the LUKS header on LUKS1, and which older LUKS2
  builds still use — is absent too **[measured]**.
- `clevis-luks-bind/unlock` are C programs against `libcryptsetup` plus
  `luksmeta`; that is the only part we actually need to replace, and replacing
  it with `cryptsetup open --key-file -` removes the dependency entirely.
- Nothing in the Tang pins needs systemd; the only systemd coupling in the
  ecosystem is Tang's *server* socket activation, and OpenWrt already runs
  `tangd -l -p 9090` standalone **[measured]**.

## Why the vendored pin is the right size

The decrypt pin performs: base64url header decode → `clevis.pin` check →
advertisement thumbprint check against `kid` → ephemeral `ECMR` key →
`jose jwk exc` → `POST $url/rec/$kid` (`application/jwk+json`) → second ECDH →
`jose jwe dec`. Every step is one `jose` subcommand; the script is a reference
implementation of the protocol, not a library. Curve is EC P-521 (`ECMR`), JWE
`ECDH-ES`/`A256GCM` **[measured from the scripts]**.

## Provisioning flow (ticket 14)

1. On a workstation (or on the router once, before locking down): create the
   LUKS2 container with a forced small Argon2 cost
   ([PBKDF facts](../sources/cryptsetup-luks2-pbkdf-memory.md)).
2. Add keyslot 0 = printed recovery passphrase (PBKDF2, ~1 s).
3. Add keyslot 1 = 32 random bytes; pipe them to
   `clevis encrypt tang '{"url":"https://tang.example","thp":"<pinned sig
   thumbprint>"}'` and store the JWE as `vault.jwe`.
4. Pin the signer thumbprint (`thp`) rather than using `-y`; a `-y` bind trusts
   whatever advertisement it fetched, which is the one thing the thumbprint
   check exists to prevent.
5. Boot test: unlock over HTTPS **before** WireGuard; fail to setup AP on any
   error; time the unlock on the real 580 MHz CPU.

## Effort and risks

- Effort: **1–2 days** for vendoring + ash port + boot integration; the
  protocol work is done.
- Main risk is not crypto, it is **flash/RAM budget** (3.3 MB for the
  cryptsetup closure) and the **PBKDF default** (64 MiB cap on 128 MB). Both
  are decided at image-build and format time, not at runtime.
- Second risk: **bash**. The pins use arrays, here-strings and `read -d`; if
  bash is unacceptable, port to ash before shipping, and keep the upstream
  scripts as the test oracle.
- Third risk: **JWE/provisioning coupling** — the URL embedded in the JWE must
  be the public HTTPS URL, not a WG-only address or a LAN hostname that only
  resolves on the fleet side. The reachability decision (direct HTTPS, with
  WG-only archived) is in
  [Tang reachability options](tang-reachability-options.md).

## Open uncertainties

- cryptsetup RSS and Argon2 wall-clock on `mipsel_24kc` are unmeasured; only
  the memory parameter is known exactly.
- 25.12 installed sizes are approximated from 24.10 opkg metadata (identical
  package versions).
- Whether `lvm2` can be dropped from the cryptsetup build for a smaller image
  was not investigated; the OpenWrt Makefile depends on it unconditionally.
- The ash port was not written or tested here.
