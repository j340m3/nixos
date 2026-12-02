# 17 — Acceptance field test

Type: task
Status: open
Blocked by: 10, 11, 13, 14, 15, 16

## Question

Verify the device end-to-end and record the evidence:

- known-network auto-join after power-on;
- open network + portal login, including a failing portal → setup AP;
- Tang unlock over HTTPS/443, and the vault staying locked after Tang is
  disabled or its old keys are deleted;
- the JWE as a bearer credential: a copy unlocks while Tang is enabled, and
  rotation revokes it;
- kill-switch: no client traffic before the handshake, traffic after;
- failover ethernet ↔ STA;
- power-pull recovery, USB removal, missing/corrupt card;
- measured throughput for each mode.

The ticket is resolved only when every line has a pass/fail result and the
runbook matches observed behaviour.
