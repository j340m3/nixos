---
status: current (researched 2026-10-17)
source: https://nixos.org/manual/nixos/unstable/#module-security-acme
topic: NixOS manual ACME chapter — nginx integration, webroot/HTTP-01, DNS-01, groups, reload wiring, regeneration
---

# Source: NixOS manual — «SSL/TLS Certificates with ACME» (unstable)

Fetched 2026-10-17 (chapter `#module-security-acme`, module `nixos/modules/security/acme` + lego frontend).

## Chapter structure (10 sections)

1. Prerequisites — port 80 reachable or DNS provider; `security.acme.acceptTerms`, `security.acme.defaults.email`.
2. ACME certificates in Nginx — `services.nginx.virtualHosts.<name>.enableACME` + `forceSSL` (module-created `acme-<host>.service` uses nginx itself as challenge responder); **`acmeRoot = null`** disables HTTP-01 file serving (for DNS-01).
3. ACME in Apache/httpd.
4. Manual HTTP-01: `security.acme.certs."foo"` with `webroot = "/var/lib/acme/.challenges"`, `group = "nginx"`, `extraDomainNames` for SANs; key.pem/fullchain.pem land in `/var/lib/acme/<cert name>/`.
5. DNS validation: `dnsProvider = "rfc2136"` (or any lego provider, cloudflare etc.) + **`environmentFile`** holding the token/secret (must not be world-readable or in the store); `dnsPropagationCheck = false` only for local DNS.
6. DNS-01 with your existing vhosts: set `security.acme.defaults.*` once, then per-vhost `enableACME = true; acmeRoot = null;`.
7. Root-owned certs: services refusing non-root certs (PostgreSQL, OpenSMTPD) via `LoadCredential` in the consuming unit + **`postRun = "systemctl restart …"`** (not reload — reload would skip new LoadCredential). Default flow: everything can use `systemctl reload` because the module wires reload units for the well-known consumers (nginx reload on renewal is wired by `enableACME`).
8. Regenerating: delete `/var/lib/acme/<cert>/`, restart the cert unit.
9. JWS verification error fix.
10. Reload dependencies: `security.acme.certs.<name>.reloadUnits = [ … ]` for services that need a reload on renew (e.g. postfix/dovecot pattern).

## Facts relevant to this fleet

- Per-cert submodules live at `security.acme.certs.<name>`; `defaults` can carry email/webroot/dnsProvider/environmentFile/dnsPropagationCheck for all certs (exactly the pattern `modules/acme.nix` uses — shared defaults, per-service certs).
- `group` on the cert controls which group may **read key.pem/fullchain.pem** (nginx group pattern; dnsdist needs the same access and must be a member).
- The default webroot in the manual is `/var/lib/acme/.challenges`; this fleet pins a **custom** webroot `/var/lib/acme/acme-challenge/` in `security.acme.defaults.webroot` and serves it in its own `/.well-known/` locations (modules/nextcloud.nix, modules/acme.nix).
- LE rate limits and propagation waiting are the chapter's two operational concerns; `dnsPropagationCheck` is on by default for dnsProvider certs.
