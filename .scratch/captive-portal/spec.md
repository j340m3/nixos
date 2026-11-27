# Captive-portal circumvention

Status: parked. The prototype lives at `modules/_parked/captive-portal.nix`
and no host imports it. Target hosts: `slinky` and `lenny`, opt-in.

## Problem

A captive portal intercepts HTTP/DNS and blocks general internet access until
the user authenticates. When the portal is unusable (broken login, no account,
blocked auth), the host still needs a path out for the fleet's normal tools.
The research pages under `docs/wiki/` describe the strategies; this spec
records what the feature is meant to do.

See [captive-portal-circumvention](../../docs/wiki/concepts/captive-portal-circumvention.md)
and the [approach comparison](../../docs/wiki/syntheses/captive-portal-bypass-comparison.md).

## Scope

- Opt-in per host via `services.captivePortal.enable`; never automatic.
- First targets: `slinky` (uConsole, travel) and `lenny` (X230, travel).
- Strategies, in order:
  1. Inspect the network: does DNS resolve, or is only HTTP intercepted?
  2. DNS tunnel (iodine) when unauthenticated recursive DNS is allowed.
  3. SSH SOCKS or VPN to a reachable fleet host once any path exists.
  4. Hosts/dnsmasq tricks only for portal detection endpoints, not as a
     general bypass.
- Secrets (iodine password, SSH identity) come from sops; no plaintext in the
  store or the repo.

## Prototype status

`modules/_parked/captive-portal.nix` is a first sketch, not supportable yet:

- `dnsmasq.extraConfig` is declared but never applied.
- iodine receives the password on the command line (`-P "$(cat ...)"`), which
  exposes it in the process table.
- the SSH SOCKS unit runs as `nobody` and has no identity/key handling.
- no tests, no eval checks, and no server-side design (who hosts `iodined`,
  which DNS zone is delegated).

## Acceptance criteria for promotion

- A host can opt in without changing global networking.
- Secrets come from sops; no value appears in logs or process arguments.
- Works on at least one real portal, with a documented fallback when the
  selected strategy is blocked.
- `just check` evaluates the enabled configuration; the module is covered by
  an eval check like `upgrade-health`/`peerpatrol`.
- The wiki page links the implementation and records the verified setup.

## Non-goals

- Automatic bypass on networks where it violates the operator's agreement.
- Always-on VPN or a permanent DNS tunnel.
- Circumventing authentication on networks the operator does not control
  without permission.

## Open questions

- Where does `iodined` live (a VPS? a WG hub?) and which domain/NS delegation?
- Which strategy is the default, and how is "portal present" detected?
- Should the feature hook NetworkManager dispatcher events, or run as a manual
  command/service?
- How do we test a portal in CI without a real captive network?
