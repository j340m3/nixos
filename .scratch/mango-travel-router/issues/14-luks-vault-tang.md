# 14 — LUKS vault and Tang unlock

Type: task
Status: open
Blocked by: 06, 10

## Question

Implement the secrets vault:

- LUKS partition on the USB card; formatting/mounting idempotent;
- Tang binding reachable directly over HTTPS/443 (valid certificate, pinned
  `thp`);
- unlock before WireGuard, key material only in RAM;
- treat `vault.jwe` as a bearer credential, not harmless ciphertext;
- inject PSKs into `wpa_supplicant`; wipe on shutdown;
- fail closed to the setup AP when Tang is unreachable or the vault is missing.

No PSK in NOR, ever. Include Tang key rotation, lost-device disable plus
permanent revocation (rotate and delete old keys), and a recovery path when the
card is absent or corrupt.
