# /etc/hosts tricks for captive portals / local resolution

- NixOS: `networking.extraHosts` configures `/etc/hosts` (read-only store path otherwise). Solène blog: https://dataswamp.org/~solene/2021-09-14-nixos-hosts.html
- General: override DNS resolution locally by mapping hostnames to IPs (bypasses DNS for those entries).

## Captive portal relevance
- Some captive portals trigger based on DNS/HTTP to specific detection endpoints (e.g. captive.apple.com, connectivitycheck.gstatic.com, etc.). Redirecting or resolving those differently can affect portal detection.
- Can point detection domains to a local server or to an IP that returns expected responses.
- Also used to force resolution when DNS is intercepted.

## NixOS pattern
```nix
networking.extraHosts = ''
  1.2.3.4 example.com
  1.2.3.5 other.example.com
'';
```
Or with `\n` strings. This writes to the generated `/etc/hosts`.
