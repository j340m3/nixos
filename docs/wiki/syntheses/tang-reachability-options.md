# Tang reachability: direct HTTPS vs WireGuard (Mango v1)

Answers the 2026-12-02 revision of the vault unlock decision: with one Mango,
should Tang be reachable directly over HTTPS/443 or only through WireGuard?
Design: [LUKS + Tang unlock](../concepts/luks-tang-unlock-flow.md); protocol:
[Tang protocol and clevis pins](../sources/tang-protocol-clevis-pins.md);
client: [Tang client options](tang-clevis-vs-custom-openwrt.md).

## Bottom line

**Direct HTTPS/443 for v1.** MITM is not the reason to hide Tang: the JWE pins
the advertisement (`kid`/`adv`) and the exchange is ECDH, so a network attacker
can relay or block but cannot derive the key. WireGuard buys per-device
revocation and keeps Tang off the public internet, but the Mango is the only
Tang client, so a global disable is acceptable. Direct also decouples the unlock
from WG: the boot order becomes uplink → Tang unlock → WiFi PSKs → WG for
traffic.

The cost: Tang is a public decryption oracle. `vault.jwe` is a **bearer
credential**, not harmless public ciphertext; anyone with it and a path to Tang
can unlock. On loss, disable Tang immediately; permanent revocation is Tang key
rotation plus deletion of the old keys. Revisit if a second device is added or
per-device revocation becomes necessary.

## Options

| option | bootstrap | revocation | exposure | complexity | verdict |
|---|---|---|---|---|---|
| **Direct HTTPS/443** | any network that reaches 443 | disable Tang, or rotate + delete keys (global) | public oracle; JWE is a credential | reverse proxy + cert + pinned `thp` | **v1** |
| **WG-only** | requires WG reachability | revoke one peer | Tang private; JWE harmless without WG | WG peer/route + `curl --interface` | backlog |
| **Hybrid WG + direct HTTPS mTLS** | either path | revoke peer or client cert | Tang public but mTLS-gated | WG + reverse proxy + per-device cert | backlog |

The hybrid is the obvious answer if per-device revocation must coexist with a
WG-independent bootstrap; it is archived because one device does not justify
the extra certificate lifecycle yet.

## Rotation and revocation

Tang keys live in its key database (the OpenWrt package's init sets the path;
upstream defaults to `/var/db/tang`). Tang picks up changes without a restart
**[measured from `tang(8)`]**.

1. Generate a new signing key (`ES512`) and derive key (`ECMR`) with
   `jose jwk gen` or `tangd-keygen`.
2. Rename the old keys with a leading `.`; they disappear from `/adv` but still
   answer `/rec/<kid>`, so existing JWEs keep working.
3. Re-wrap `vault.jwe`: decrypt the old JWE into tmpfs, re-encrypt the same LUKS
   key against the new advertisement/`thp`, replace the file, test, and wipe the
   temporary plaintext.
4. Delete the old keys only after the client is re-bound. Deleting them is the
   permanent revocation; if the old JWE cannot be decrypted, use the recovery
   passphrase to add a fresh LUKS keyslot and wrap that.

**Lost device:** disable Tang (immediate, temporary). Permanent: rotate and
delete the old keys *before* re-enabling Tang, then provision the replacement.
A temporary disable is not revocation: re-enabling the same keys makes the lost
JWE valid again. With one device this is a short operation; with several, the
global blast radius is why WG-only stays in the backlog.

## Revisit triggers

- A second device needs Tang.
- `vault.jwe` is backed up or copied off-device.
- Tang must stay reachable while a device may be lost.
- Per-device revocation or auditability becomes a requirement.
- The HTTPS proxy/certificate becomes an operational burden.

## Sources

- [Tang protocol and clevis pins](../sources/tang-protocol-clevis-pins.md) —
  pinned advertisement, ECDH exchange, rotation.
- [OpenWrt 25.12 packages](../sources/openwrt-25.12-cryptsetup-tang.md) —
  `tangd`, `jose`, `cryptsetup`.
- [LUKS + Tang unlock](../concepts/luks-tang-unlock-flow.md) — chosen client
  flow, boot order and failure modes.
