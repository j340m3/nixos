# RNS/borg offline test harness

Research and implementation notes for the offline harness that verifies the
borg-over-Reticulum path without real hosts. Decision record:
[ADR-0021](../../adr/0021-rns-borg-test-harness.md). Shipped by the
`rns-test-harness` branch.

## Why

The pricklepants → woody borg path (ADR-0015, hardened by ADR-0017) is
security-sensitive: a listener runs `borg serve --append-only
--restrict-to-path …` behind a forced command, an allowlist, and a fail-closed
destination gate; clients reach it through a shim that replaces `ssh` for
`-rns` hostnames. Before this harness the only verification was a real rebuild
and a backup window, so deny paths and recovery were effectively untested.

## Layers

### Fast layer — `just test-rns`

No VM, no KVM, no secrets.

- `tests/rns/shim-matrix.sh` — 12 cases against a copy of the shipped shim,
  rewriting only the binary/runtime paths. Covers dispatch (rns vs non-rns),
  ledger lookup, the `-rns` marker, `-O check`, and the identity gate.
- `tests/rns/link-test.sh` — real `rnsd` ×2 (one server, one client, distinct
  `instance_name`), real patched `rnsh`, real `borg`. A loopback TCP
  interface joins the two instances. Cases:
  - accept: `borg create` + `borg list`
  - deny: append-only repository destroy (`borg delete --force`)
  - deny: `restrict-to-path` (`:/tmp/outside`)
  - deny: forced command (`-C`)
  - deny: allowlist (intruder identity)
  - recover: interrupted transfer
  - recover: listener restart
  - fail: no-route bounded (timeout `rc=124`)

The production unit uses `-b 900`; the harness uses `-b 900000` so the matrix
finishes in seconds. Every other listener flag is identical to
`modules/services/rnsh-borg.nix`.

### VM layer — `just test-rns-vm`

`tests/rns/vm.nix` is a two-node `testers.runNixOSTest` (2 × 512 MiB):

- server: hostname `woody` (public/transport), imports the real
  `reticulum`, `rnsh-borg`, `rnsh-ssh`, and sops modules; no production
  sshd or nebula.
- client: hostname `pricklepants` (non-public), same modules, `rnshBorg`
  disabled; the shim and borg run against the server.
- link: static `eth1` addresses `192.168.1.1`/`.2` and a test-only oneshot
  that appends a `TCPServerInterface`/`TCPClientInterface` pair on port 4243
  to the config rendered by `reticulum-identity.service`.
- assertions: `borg create` + `list` through the installed shim, append-only
  destroy, `restrict-to-path`, forced-command rejection, and allowlist
  rejection.

The test driver's own sshd is part of the NixOS test framework; the point is
that no production `borg-server.nix` or nebula module is imported.

## Synthetic fixture

`modules/testing/rns-tests.nix` builds `rns-test-fixture` at build time:

- four fresh identities via `rnid -g`: server, borg listener, client,
  intruder;
- a throwaway age key (`age-keygen`);
- one sops-encrypted `reticulum.yaml` with `identity`, `borg_identity`,
  `rpc_key`, and `borg-test` (the client identity under a second key name);
- `facts.json` with identity hashes and rnsh destinations.

The VM test forces every sops secret onto the fixture and overrides the
client's `reticulum/identity` key to `borg-test`, so `/run/reticulum/identity`
is the allowlisted client identity. The real `secrets/` files are never read
and the test key is never committed.

## Production seams

Only two, both defaulting to today's production values:

- `services.reticulum.sshHosts` — the ledger rendered to
  `/etc/reticulum/ssh-hosts`; default is the constants roster plus
  `woody-borg-rns`.
- `services.reticulum.rnshBorg.expectedDestination` — the listener's `rnid`
  gate; default is the host's borg identity from constants; empty fails
  closed.

Everything else in the test is test-only wiring (fixture paths, eth1
addresses, the appended TCP link, the repo bootstrap).

## rnsh gotchas the harness encodes

- A remote command must come after `--`; without it the command list is empty
  and the listener silently runs its default command.
- `-m` is required for the initiator to return a nonzero exit on a remote
  rejection; without it the client exits 0.
- Client stdin must be a pipe (`printf "" | rnsh …`), not `/dev/null`: rnsh
  registers fd 0 with epoll, and epoll refuses regular files (`EPERM`).
- The listener's rejection strings are `Remote command line not allowed by
  listener` and `Identity not allowed`; they surface on the client, not at
  the listener's default log level.
- `borg serve --append-only` blocks repository destroy but explicitly allows
  archive deletion; the deny test therefore targets the repository.

## Operational notes

- Stale `rnsh` listeners poison a shared rnsd instance (`digest received was
  wrong`). The fast harness uses unique per-run `instance_name`s and ports.
- The VM test's sops age key cannot be a store path (sops-nix rejects it), so
  a oneshot copies the fixture key to `/var/lib/sops-nix/key.txt` before
  `sops-install-secrets`.
- The rnsh derivation is patched to drop the 50 ms `close_stdin` SIGTERM so
  the process poll can report the remote exit code, and to require the shared
  instance.

## Limits

Out of scope for this harness: concurrent clients, the prune timer, the
NAS/offsite leg, and throughput. The fast layer proves protocol and security
behaviour, not 1 GB performance.
