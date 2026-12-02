---
status: current (researched 2026-10-17)
source: https://nixos.org/manual/nixos/unstable/#module-services-networking-pihole-ftl , https://mynixos.com/nixpkgs/options/services.pihole-ftl , https://wiki.nixos.org/wiki/Pi-Hole , https://tracker.security.nixos.org/issues/NIXPKGS-2026-0992
topic: pihole-FTL v6 in nixpkgs (services.pihole-ftl / services.pihole-web), dnsmasq interplay, FTL 6.x RCE advisories
---

# Source: nixpkgs pihole-FTL module (manual chapter + wiki + security tracker)

Fetched 2026-10-17. NixOS unstable now has a dedicated manual chapter **«pihole-FTL»** (`#module-services-networking-pihole-ftl`) — Pi-hole v6 (FTL engine) is packaged as two NixOS services:

- `services.pihole-ftl` — the DNS resolver/filter engine. Module path `nixos/modules/services/networking/pihole-ftl{,-setup-script}.nix`. Options (per MyNixOS listing, 17 options): `enable`, `settings` (map mirroring **pihole.toml**, e.g. `dns.upstreams`, `dns.hosts`, `dhcp.*`, `webserver.port`, `webserver.api.password` hash), `lists` (url/type=enums block|allow/…), `useDnsmasqConfig` («Import options defined via `misc.dnsmasq_lines`» — the module can *inherit* a `services.dnsmasq.settings`-style config into pihole.toml), `openFirewallDNS/DHCP/Webserver`, `privacyLevel`, `queryLogDeleter`, `stateDirectory`, `logDirectory`, `macvendorURL`, `package`/`piholePackage`, `user`/`group`.
- `services.pihole-web` — the v6 web UI (`ports = [ "443s" ]` in wiki example).

## Version / security state (2026)

- FTL v6.x shipped several newline-injection RCEs via config fields rendered into generated dnsmasq config: `dns.cnameRecords` (GHSA-28g5-gg88-wh5m), `dns.upstreams` (GHSA-23w8-7333-p9fj) both fixed in **6.6** (NIXPKGS-2026-0992), and `dns.interface` (GHSA-9cqv-839p-gpq2) fixed in **6.6.1** — that one notes the config API is unauthenticated when no admin password is set, enabling network-adjacent code execution through a DHCP dhcp-script. Unstable/26.05 are at **6.7/6.7.1**.
- pihole packages are **not on 25.05 stable**; users combine stable + unstable overlay (github issue #440728: `services.pihole-ftl.piholePackage` bug, opened 2025-09).

## DNS-tunnel / amalgam context

The older manual page (nixos.wiki, NixOS 26.05 era) shows the `resolved.DNSStubListener=no` + dnsmasq-style settings coexistence pattern; the official wiki example binds 53 and points the router's DNS at the host. On a **public VPS** an open resolver (any ACL can ask, cache on) is the classic DNS amplification/tunneling worry — relevant to `modules/pihole.nix` which instead runs **dnsdist** with `setACL('0.0.0.0/0','[::]/0')` (see concepts/web-services-stack.md).

## Key comparison point

The repo's "pihole" predates this module's arrival and implements family filtering with `services.dnsdist` (lua `addAction(RegexRule…, SpoofAction)`), not FTL; `services.pihole-ftl` is the upstream-native alternative if/when the module is revisited.
