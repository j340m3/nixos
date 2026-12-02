# Synthesis: rnsh retirement audit — should the borg bridge switch away from "archived" rnsh?

Audit question (2026-11-13): woody runs two rnsh listeners (`rnsh-nix` as
remotebuild, `rnsh-borg` as borg, both `-l -b 900 -C -i <id> -a <hash>… -- <cmd>`)
behind the ssh shim; the rnsh GitHub repos are archived. Should the fleet move
to an alternative (rsReticulum, rnx, …)?

**Verdict: no switch. The premise is wrong — the deployed rnsh is not the
archived repo, and every candidate alternative is strictly worse for this use
case today.**

## The five questions, answered

1. **Fixed-command enforcement**: with `-C`, client-supplied cmdlines terminate
   the session ("Remote command line not allowed by listener",
   `session.py:314-318`); execution is exactly the `--` command. `-a`
   authenticates by cryptographic proof of client key possession (LINKIDENTIFY
   signature validated in `Link.py:969-980`, then truncated-hash compare,
   `session.py:200-209`). `-C` disables client cmdlines; listener-side default
   is already "no remote command" (`listener.py:73`). Server is authenticated
   to the client by the link proof (destination-identity Ed25519 signature,
   `Link.py:~410-446`). Detail: [rnsh-listener-security](../concepts/rnsh-listener-security.md).
2. **rpc_key**: protects only the shared instance's local control-plane RPC
   (interface attach/detach/reload, path drops, blackholing, topology reads);
   HMAC-authed `multiprocessing.connection` on `127.0.0.1:37429` or, on Linux
   by default, the abstract socket `@rns/default/rpc` (the configured ports are
   inert unless `shared_instance_type = tcp`). With the key = control-plane
   admin (routing DoS/recon); without it, attaching processes fail with
   AuthenticationError at the first LINKIDENTIFY (`Link.py:981`) — the exact
   failure the fleet's per-host rpcKey derivation was built for. The packet
   data plane has no auth (localhost-scoped only). Sources:
   [rns-shared-instance-rpc](../sources/rns-shared-instance-rpc.md).
3. **Project status**: `markqvist/rnsh` (fork of acehoss's original) is
   archived (last push 2026-04-26) — but rnsh was **rewritten by Mark Qvist and
   merged into RNS itself ~2026-04-28**, ships in the `rns` PyPI package as
   `rnsh=RNS.Utilities.rnsh.rnsh:main` (`setup.py:186`), relicensed Reticulum
   License, actively developed inside the RNS repo (commits through
   2026-11-01; 1.5.7→1.6.0 delta = one line). nixpkgs (flake-pinned, evaluated
   2026-11-13) has `python3Packages.rns` **1.5.7**; PyPI latest is 1.6.0
   (2026-11-07). The deployed patched copy (`rnshPatched`) therefore tracks a
   maintained upstream. Sources: [rnsh-bundled](../sources/rnsh-bundled-rnsh.md).
4. **Alternatives**: "rsReticulum" = **ratspeak/rsReticulum** (not
   mmahdavi — that repo does not exist): Rust, self-declared experimental,
   baseline Reticulum 1.4.2, active (2026-11-10), ships `rnsh-rs` with the same
   CLI — but PRs closed, not on the official community-implementation list
   (only microReticulum and Reticulum-Go are), and the RNS README explicitly
   warns against unlisted implementations. Beechat's Reticulum-rs is a library
   + daemon with no shell tooling. Bundled `rnx` does client-driven *arbitrary*
   command execution (`rnx.py:155-179`) — the opposite of the borg contract.
   No official rnsh replacement exists because rnsh became first-party.
   Sources: [rust-reticulum-implementations](../sources/rust-reticulum-implementations.md).
5. **Advisories/threat model**: zero CVEs/GHSAs for RNS/rnsh (the single NVD
   "Reticulum" CVE is Mozilla Hubs Cloud, unrelated). RNS Links give forward
   secrecy via per-link ephemeral X25519 ECDH, initiator anonymity, and
   destination-hash-pinned server authentication; key compromise costs the
   identity's *future* authenticity, not past traffic. The public transport
   node sees only encrypted relay traffic. Sources:
   [rns-advisories-and-threat-model](../sources/rns-advisories-and-threat-model.md).

## Audit findings for the current design (action items, no code written)

- **Sound**: `-C` + `--append-only --restrict-to-path` + per-client allowlists
  + dedicated non-root listener identities + explicit hex rpc_key + config at
  0640 root:reticulum. This matches every hardening lever the code exposes.
- **Flag (verify on woody)**: since `shared_instance_type` is not set to
  `tcp`, the config's `shared_instance_port`/`instance_control_port` are
  inert on Linux; actual channels are abstract sockets `@rns/default` and
  `@rns/default/rpc`, connectable by *any* local user. The RPC key is the only
  thing gating the control plane; the data plane relies on localhost scoping.
  Either document this explicitly or set `shared_instance_type = tcp` if
  predictable binding is preferred.
- **Flag (residual risk, by design)**: any process able to read
  `/etc/reticulum/config` (root:reticulum 0640) holds the rpc_key = control
  plane of the transport node. The existing group model (readers =
  listener users only) is therefore exactly right; don't widen it.
- **Watch**: rnsh `rnsh -l` with no `--` command runs the *login shell* of the
  listener user — the unit's fixed command is what keeps rnsh-borg safe;
  keep the rnid destination-hash gate in the unit start sequence.
- **Version note**: nixpkgs rns 1.5.7 vs PyPI 1.6.0 (2026-11-07) — 1.6.0 adds
  destination-type filtering/stamps; no rnsh security delta. No urgency to
  bump for this bridge.
