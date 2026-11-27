# ADR-0021: Offline test harness for borg over Reticulum

**Date**: 2026-11-27
**Status**: accepted
**Deciders**: jeromeb

## Context

ADR-0015 moved the pricklepants backup path onto borg-over-Reticulum (rnsh)
and ADR-0017 hardened it after the F1–F6 audit. Until now the only way to
verify the path was to rebuild real hosts and wait for a backup window. That
made regressions expensive to find and impossible to exercise in CI: the
security-relevant behaviour lives in a handful of flags (`-C`, `-a`,
`--append-only`, `--restrict-to-path`), a fail-closed destination gate, and the
ssh shim that decides between rnsh and the real ssh fall-through.

The open goal is a reliable RNS path good enough to retire the ssh
fall-through, so the harness must be able to prove both the success path and
every deny path without touching production identities or the real
`secrets/` tree.

## Decision

Add a two-layer, opt-in harness under `tests/rns/`:

1. **Fast process harness** (`just test-rns`): a 12-case shim unit matrix plus
   a real-RNS integration test. The integration test runs two isolated `rnsd`
   instances on one host (distinct `instance_name`), a real patched `rnsh`
   listener with the shipped borg flags, and the real `borg` client behind a
   `BORG_RSH` wrapper. It covers accept (`create` + `list`), append-only
   repository destroy, `restrict-to-path`, forced command (`-C`), allowlist
   rejection, interrupted-transfer recovery, listener restart, and bounded
   no-route failure. The link bitrate is raised from the production `-b 900`
   to `-b 900000` so the matrix runs in seconds; every other flag matches
   `modules/services/rnsh-borg.nix`.
2. **VM gate** (`just test-rns-vm`): a two-node `testers.runNixOSTest` that
   boots the real shared modules (`reticulum`, `rnsh-borg`, `rnsh-ssh`, the
   sops module) and drives `borg create`/`list` through the installed ssh
   shim over an explicit TCP RNS link. It also re-checks the deny paths and
   the fail-closed gate. Nodes are 512 MiB; the server imports no production
   sshd or nebula.

Both layers use a build-time synthetic fixture: four fresh RNS identities
(server, borg listener, client, intruder), a throwaway age key, and one
sops-encrypted YAML. The key is never committed and the real `secrets/` files
are never read. `checks.rns-static` is the only piece wired into `just check`;
it asserts the shipped listener, shim ledger, and client-job invariants
without a VM.

Only two production seams were added, both with production-preserving
defaults:

- `services.reticulum.sshHosts` (default: the constants-derived fleet roster
  plus `woody-borg-rns`) so tests can install a synthetic ledger.
- `services.reticulum.rnshBorg.expectedDestination` (default: the constants
  borg identity for the host; empty fails closed) so the listener's
  destination check is testable without a hardcoded hash.

The harness also carries one fix to the vendored rnsh derivation: the 50 ms
`close_stdin` SIGTERM on teardown is removed so the process poll can report
the remote exit code, and the listener requires the shared instance. The VM
test appends its explicit TCP link to the rendered config with a test-only
oneshot; it does not add a third production option.

## Alternatives Considered

### Test only on real hosts
- **Pros**: no fixtures, exact production environment.
- **Cons**: slow, destructive to run repeatedly, cannot cover deny paths
  safely, and the operator must be present.
- **Why not**: the point is to make the path cheap to verify.

### Reimplement the listener/shim in the test
- **Pros**: simpler fixtures, no sops or real modules.
- **Cons**: the test would pass while the shipped flags or shim drift.
- **Why not**: the harness must exercise the shipped text and modules; only
  runtime paths are substituted.

### Add a production "test mode" option
- **Pros**: one switch for interfaces, identities, and paths.
- **Cons**: expands the production surface and risks being left enabled.
- **Why not**: the two narrow seams above are enough; the rest is test-only
  wiring.

### Use AutoInterface for the VM link
- **Pros**: no static addresses.
- **Cons**: multicast discovery in the test VLAN is less deterministic and
  does not model the explicit link the fleet uses.
- **Why not**: a static TCP client/server pair is bounded and reproducible.

## Consequences

- The fast layer is the primary regression tool; it needs no KVM and no
  secrets. It is intentionally not part of `just check` because it starts
  daemons and binds loopback ports.
- The VM layer proves the real modules, sops decoding, hardening, and the
  installed shim, but is slower and opt-in.
- The synthetic fixture's age key lives in the Nix store; sops-nix rejects
  store paths for `age.keyFile`, so the VM stages it to
  `/var/lib/sops-nix/key.txt` before `sops-install-secrets`. It is a test key
  and is never committed.
- `borg serve --append-only` blocks repository destroy but not archive
  deletion; the test asserts the destroy path, which is the boundary the
  listener actually enforces.
- rnsh requires remote commands after `--`, a pipe (not `/dev/null`) on the
  client's stdin, and `-m` to propagate a remote rejection as a nonzero exit.
  The harness encodes those facts so future rnsh changes fail loudly.

## References

- ADR-0015: borg over Reticulum (rnsh bridge)
- ADR-0017: harden borg over Reticulum (F1–F6)
- `tests/rns/shim-matrix.sh`, `tests/rns/link-test.sh`, `tests/rns/vm.nix`
- `modules/testing/rns-tests.nix` (fixture, static check, VM wiring)
- `modules/services/rnsh-borg.nix`, `modules/system/rnsh-ssh.nix`,
  `modules/system/reticulum.nix`
- Wiki: [RNS/borg offline test harness](../wiki/concepts/rns-borg-test-harness.md)
