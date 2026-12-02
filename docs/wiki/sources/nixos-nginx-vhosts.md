---
status: current (researched 2026-10-17)
source: https://nixos.org/manual/nixos/unstable/#module-services-nginx + nixos/modules/services/web-servers/nginx/default.nix (option names via search.nixos.org)
topic: nginx virtualHosts basics as used by this fleet — vhost submodule, proxyPass, useACMEHost vs enableACME, letSENCRYPT, listen
---

# Source: nginx + virtualHosts basics (NixOS manual, unstable)

## The vhost submodule

`services.nginx.virtualHosts.<name>` creates an nginx server block named after the attribute. Key options this fleet relies on (declared in `nixos/modules/services/web-servers/nginx/default.nix`):

- `enable` (default true), `serverName` (defaults to the vhost name), `serverAliases`, `listen` (overrides implicit port setup), `onlySSL` / `forceSSL` / `addSSL` / `quic`/`http3` variants.
- `locations.<uri>.{proxyPass, proxyWebsockets, root, return, recommendedProxySettings → services.nginx.recommendedProxySettings, extraConfig}` — `proxyWebsockets = true` wires `Upgrade`/`Connection` headers (used on files.dabergmann.de → nextcloud and needed for vaultwarden notification hubs upstream).
- TLS: `enableACME = true` creates a matching `acme-<vhost>.service` (HTTP-01 via nginx, webroot default `/var/lib/acme/.challenges`); `useACMEHost = <cert>` binds the vhost to an **independently declared** `security.acme.certs.<name>` (used when one cert covers several vhosts via `extraDomainNames`); `sslCertificate`/`sslCertificateKey` for self-managed PEMs (used on pricklepants `virtualHosts.localhost` with `/etc/nixos-selfsigned.crt`).
- Recommended presets: `recommendedGzipSettings`, `recommendedOptimisation`, `recommendedProxySettings`, `recommendedTlsSettings` (vaultwarden module sets only gzip; fleet does not use the rest).

## Integration points used in this repo

- One nginx per public host: mrpotatohead (nextcloud files vhost + files.dabergmann.de proxy), pricklepants (vaultwarden), buzz (challenge-only vhost for dns.kauderwels.ch since dnsdist terminates DNS itself).
- `services.nginx.group` is reused as the ACME cert group so nginx (and added members like dnsdist) can read the PEMs.
- Since the modules enable nginx themselves, the global config avoids `services.nginx.recommended*` except where set explicitly.
- HTTP/80 in each public module's firewall list is load-bearing: it serves the ACME challenge via the `/.well-known/` location or `enableACME`'s generated matcher.
