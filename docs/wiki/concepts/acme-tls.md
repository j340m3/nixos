---
status: current (researched 2026-10-17; dnsdist renewal gap FIXED 2026-10-18, see §Reload)
sources: repo modules/acme.nix, nextcloud.nix, vaultwarden.nix, pihole.nix + sources/nixos-manual-acme.md, sources/nixos-nginx-vhosts.md + modules/common/ssh.nix (ports)
---

# ACME / TLS across the fleet

## Defaults (shared)

`modules/acme.nix` sets globally: `security.acme.acceptTerms = true`, `defaults.email = jerome.bergmann@posteo.de`, `defaults.webroot = "/var/lib/acme/acme-challenge/"`. Each module that terminates TLS declares **its own `security.acme.certs.<domain>`** and imports this file for the defaults (module header comment). Certificate issuance is per service, not wildcard.

## Providers / challenges in use

- **HTTP-01 via webroot, no DNS challenge**: the commented-out `dnsProvider = "cloudflare"` block in `modules/nextcloud.nix:176-179` is *not* active; the cloudflare token `environmentFile` placeholder was never filled in. Every cert renews against the webroot at `/var/lib/acme/acme-challenge/`.
- Two patterns coexist:
  1. `enableACME = true` per vhost (module-managed cert units): vaultwarden's vhost, dns.kauderwels.ch challenge vhost.
  2. Explicit `certs.<name>` + vhost `useACMEHost` + a hand-served `/.well-known/` location: nextcloud (`modules/nextcloud.nix:181-209`). The root served in nginx is the *custom* webroot from defaults — note the NixOS-manual default is `/var/lib/acme/.challenges`, so this fleet deliberately uses its own root.
- Only mrpotatohead/buzz/pricklepants (the public VPSes with nginx) terminate TLS for the internet. woody has **no nginx TLS front end** — its services are raw port over LAN/nebula (concepts/web-services-stack.md).

## One cert, two domains (SAN reuse)

`certs.nextcloud.kauderwels.ch` carries `extraDomainNames = [ "files.dabergmann.de" ]`, and a separate `certs.files.dabergmann.de` is *also* declared — both have `group = services.nginx.group` so nginx can read them. The files.dabergmann.de vhost pins `useACMEHost = "files.dabergmann.de"`, i.e. it uses its **own** cert; the SAN sharing on nextcloud's cert means either PEM can serve either vhost if the pinning ever changes.

## sops → ACME wiring

There is **none today**: HTTP-01 with webroot needs no credentials, so `security.acme` consumes nothing from sops on any host. The place a sops secret would hook in is `environmentFile` (DNS-01 tokens like `CLOUDFLARE_DNS_API_TOKEN`), the same pattern as other sops-served files with `restartUnits` (e.g. `sops.secrets."filen/nextcloud.conf"`). sops *does* feed the services behind TLS: nextcloud's `secretFile`/admin pass, paperless' passwordFile — decrypted at activation into sops paths, then referenced by the service options (concepts/sops-nix.md).

## Reload / restart wiring for renewals

- nginx vhosts with `enableACME` get wired automatically — the acme module reloads nginx on renewal (manual section 2). Vhosts where the cert was declared via `certs.<name>` (nextcloud, dns.kauderwels.ch) rely on `group = nginx` + the manual's standard nginx-reload behavior for `useACMEHost` vhosts.
- **Fixed 2026-10-18** (`modules/pihole.nix`): the dns cert binds to `reloadServices = [ "dnsdist.service" ]`. The dnsdist unit exposes **no ExecReload**, and the ACME renewal unit (`acme-renew-<name>`) runs `systemctl --no-block try-reload-or-restart <units>` — with no ExecReload, systemd falls back to a full restart, which is what dnsdist needs (it reads `${certDir}/fullchain.pem`+`key.pem` only at startup, `addTLSLocal`). Evaluated on buzz: `security.acme.certs."dns.kauderwels.ch".reloadServices` = `[ "nginx.service" "dnsdist.service" ]` (merged with nginx's own reload entry from `enableACME`).
  > Upstream API note: `security.acme.certs.*.restartUnits`/`reloadUnits`/`stopUnits` DO NOT EXIST at the fleet's nixpkgs rev (the acme module became a directory `nixos/modules/security/acme/`); the single wiring knob is `reloadServices` (acme default.nix:770, execution at :517-518). Earlier wiki drafts and pages/s. nixos-manual-acme.md that speak of `restartUnits` for `security.acme` are stale on this point — for sops secrets the analogous option `sops.*.restartUnits` still exists (different module).
- pricklepants' non-ACME self-signed vhost (`virtualHosts.localhost` on port 442, `/etc/nixos-selfsigned.*`) is machine-local scaffolding, unrelated to fleet TLS.

## Rate limits & last resorts

manual facts: regen = delete `/var/lib/acme/<name>` + restart the cert unit (section 8); rate-limit escape hatch = DNS-01 (`dnsProvider` + `environmentFile`, propagation check off for local DNS); root-owned-consumer pattern via LoadCredential + `postRun restart` would apply if a service refused non-root PEMs (not the case here — nginx and dnsdist both run under group-readable certs).

## Ports recap (firewall vs challenges)

`networking.firewall.allowedTCPPorts = [ 80 443 ]` appears in nextcloud/vaultwarden modules (mrpotatohead/buzz/pricklepants); 80 is load-bearing for HTTP-01. SSH on `constants.sshPort` (42069) via modules/common/ssh.nix is independent of ACME; buzz's DNS ports (53 udp/tcp, 853 tcp) are for dnsdist, not the challenge.
