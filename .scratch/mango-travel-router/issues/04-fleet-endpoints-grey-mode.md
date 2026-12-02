# 04 — Fleet endpoints and grey mode

Type: grilling
Status: resolved
Blocked by:

## Question

Where do the tunnel and portal endpoints live, and how is permissive mode gated?

## Answer

**Endpoints:** pricklepants is the existing WireGuard hub and the likely
rendezvous. All fleet VPS have stable IPs in DNS. Add a dedicated `mango` WG
peer; SSH-over-443/SOCKS and iodine can live on the same host (or another VPS if
ports conflict). buzz is currently broken and is excluded until the operator
says otherwise. Iodine needs a delegated NS subdomain; confirm DNS control in
ticket 11.

**Grey mode:** the Mango's physical toggle selects **strict** (per-SSID
allowlist only) vs **permissive** (any available network). Permissive mode is
used only on networks where the operator has prior permission. The toggle is a
master arm, not a per-network judgement; the allowlist scopes strict mode.
