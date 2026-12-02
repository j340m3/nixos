# 14 — LUKS vault and Tang unlock

Type: task
Status: open
Blocked by: 06, 10

## Question

Implement the secrets vault:

- LUKS partition on the USB card; formatting/mounting idempotent;
- Tang binding reachable only through WireGuard;
- unlock after the WG handshake, key material only in RAM;
- inject PSKs into `wpa_supplicant`; wipe on shutdown;
- fail closed to the setup AP when Tang is unreachable or the vault is missing.

No PSK in NOR, ever. Include key rotation, lost-device revocation and a recovery
path when the card is absent or corrupt.
