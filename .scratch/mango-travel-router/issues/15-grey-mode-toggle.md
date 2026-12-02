# 15 — Grey-mode toggle and allowlist

Type: task
Status: open
Blocked by: 10

## Question

Read the Mango's physical toggle in OpenWrt (gpio-keys/DTS), and expose:

- **strict**: only SSIDs on the allowlist may be joined/automated;
- **permissive**: any available network may be used (prior permission assumed by
  the operator).

Make the toggle a master arm, with the allowlist scoping strict mode. Harden it
so a config error or missing GPIO cannot silently arm permissive mode, and log
the mode transitions to the (remote) log.
