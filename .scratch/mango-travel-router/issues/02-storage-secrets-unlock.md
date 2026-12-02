# 02 — Storage, secrets and unlock

Type: grilling
Status: resolved
Blocked by:
Revised by: 19 (Tang reachability, 2026-12-02)

## Question

Where does writable state live, how are saved network credentials protected at
rest, and what is the boot/unlock sequence?

## Answer

> **Revised 2026-12-02:** Tang reachability is now direct HTTPS/443 (ticket 19).
> The unlock sequence below is historical; the rest of the decision stands.

**Storage:** read-only squashfs + `tmpfs` overlay, with all config baked into
the image. NOR is written only by sysupgrade, so there are no routine writes and
no persistent logs on it. The USB card carries the LUKS vault, logs and backups;
it is not in the boot path. Keep a TFTP recovery image.

**Secrets:** no network PSK is ever stored in NOR — it could be read out of the
flash, and the operator does not want to have to change every network on loss.
WireGuard credentials may be stored locally obfuscated; they are rotated and
revoked through the repo/sops on loss, so extraction is acceptable.

**Unlock sequence:** join an open network or plug in ethernet → bring up
WireGuard with the local key → reach **Tang over WireGuard only** → unlock the
LUKS vault into RAM → inject the PSKs into `wpa_supplicant` → join the best
known network. If no bootstrap network exists (e.g. home WPA2-only after a
powerbank death), fall back to the setup AP. No "home PSK in NOR" exception.

Tang being reachable only through WG is what makes revocation meaningful: a
stolen device whose `mango` peer is revoked cannot reach Tang and the vault
stays locked. There is no TPM, so this is the strongest option that preserves
the bootstrap; a YubiKey via a powered hub is a later possibility.

**Flash wear:** there is no P/E-cycle gauge for SPI NOR. Identify the chip from
its JEDEC ID and datasheet endurance, count sysupgrades on the USB card, and
watch bad blocks. With a read-only root the only writes are sysupgrades, so
wear is negligible; power loss during a flash is the real risk.

## Revision (2026-12-02)

Tang reachability changed to **direct HTTPS/443**; see ticket 19. The vault is
unlocked before WireGuard, then WG is brought up for traffic. The rest of this
decision (tmpfs, LUKS, no PSK in NOR, fail-closed setup AP) stands. WG-only and
hybrid mTLS are archived in ticket 19.
