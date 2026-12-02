# 16 — Hotspot, routing and kill-switch

Type: task
Status: open
Blocked by: 10, 11

## Question

Configure the client-facing side:

- hotspot SSID/PSK (secret), WPA2 vs WPA2/WPA3 mixed, client isolation;
- DHCP/DNS and the IPv6 policy (block, or tunnel if supported);
- policy routing so client traffic uses the tunnel, with the portal exception
  before the handshake;
- DNS leak prevention and a **kill-switch**: drop client traffic until a recent
  WG handshake exists;
- measure the STA+AP throughput penalty and record it.
