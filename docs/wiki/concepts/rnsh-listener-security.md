# Concept: rnsh listener semantics (bundled rnsh, rns 1.5.7/1.6.0)

Code-verified answers for the borg-over-RNS audit. Sources: sdist
`RNS/Utilities/rnsh/*` and `RNS/Link.py` (1.5.7, sha256 `2bb48232…`), lines as
in that tree. Provenance in [rnsh-bundled](../sources/rnsh-bundled-rnsh.md).

## Q1 — Can an authenticated client request arbitrary commands?

**No, if the listener is started with `-C` (`--no-remote-command`) — which is
also the code default for listeners.** The listener's `-- <command>` becomes
`default_command` (`listener.py:147-166`); on link establishment each session
runs the fixed protocol handshake and then `_start_cmd`:

```python
# session.py:314-321
self.cmdline = []
self.cmdline.extend(self.default_command)
if not self.allow_remote_command and cmdline and len(cmdline) > 0:
    self.terminate("Remote command line not allowed by listener")
    return
if self.remote_cmd_as_args and cmdline and len(cmdline) > 0: self.cmdline.extend(cmdline)
elif cmdline and len(cmdline) > 0:                           self.cmdline = cmdline
```

- With `-C`: any non-empty client cmdline ⇒ session terminated. Execution is
  exactly `-- <command>` (woody: `borg serve --append-only --restrict-to-path …`).
- With `-A` (`--remote-command-as-args`): client cmdline is *appended* to the
  fixed command's argv (still not arbitrary program choice).
- Without `-C`/`-A`: client cmdline *replaces* the default — arbitrary exec
  (classic SSH-like mode). The argparse help states each mode
  (`args.py:56-62`).
- Default `-C` value for listeners: `listener.py:73` `_no_remote_command =
  True` and `listen(..., no_remote_command=True)` (`listener.py:121`). Note the
  CLI flag defaults to False, so an explicit `-C` in the unit is belt-and-braces
  and the systemd unit's explicit `-C` is correct.
- Extra hardening observed: the subprocess gets a minimal env with
  `RNS_REMOTE_IDENTITY` set to the authenticated client's hash
  (`session.py:335-337`).

## Q1 — What does `-a <hash>` authenticate?

Cryptographic possession of the client identity's private key — **not** mere
hash matching of an unverified claim:

1. Client calls `link.identify(identity)` after establishment
   (`initiator.py:183-187`; `-N` suppresses this).
2. The LINKIDENTIFY packet carries public key + Ed25519 signature over
   `link_id + public_key`, decrypted with the link key; RNS validates the
   signature before constructing the identity (`Link.py:969-980`).
3. rnsh then compares `identity.hash` (truncated SHA-256 of the public key,
   `Identity.py:787-789`) against the allowlist (`session.py:200-209`); no
   match ⇒ terminate("Identity not allowed"). Allowlist hashes must be exactly
   16 bytes hex (`listener.py:180-191`); `-a` may be repeated; a
   `~/.rnsh/allowed_identities`-style file is supported and hot-reloaded on
   every link (`listener.py:87-109, 201-204`).
4. With no allowlist entries and auth enabled, the listener warns and accepts
   nothing (`listener.py:198-199`). `-n`/`--no-auth` disables auth entirely —
   never used in woody's units.

So the allowlist is a hash-pinned key check: an attacker needs a keypair whose
public key hashes to the allowlisted hash AND can complete the link + signing
handshake. The 128-bit truncated hash makes substitution infeasible.

## Q1 — Is the server authenticated to the client?

Yes, by the RNS Link handshake itself: the client only activates a link after
verifying the link proof — an Ed25519 signature over
`(link_id, peer_pub, peer_sig_pub, signalling_bytes)` made by the
**destination identity's original signing key** (`Link.py:~410-446`; "Invalid
link proof signature received … Ignoring" otherwise). Because the destination
hash embeds a hash of that same public key (manual, understanding.md
"Destinations"), reaching a destination hash means reaching the holder of the
matching private key. Additionally the client runs a version handshake
(VersionInfoMessage/protocol v1, `protocol.py:47,109-118`) inside the encrypted
link. The server is *not* "identified" as an extra step — link proof is the
authentication.

## Q2 — shared instance / rpc_key summary

Full detail with line numbers:
[rns-shared-instance-rpc](../sources/rns-shared-instance-rpc.md). Short form:

- `instance_control_port`/`rpc_key` protect only the **local control-plane
  RPC** of the shared instance (attach/detach/reload interfaces, drop
  paths/announce queues, read path/rate tables and interface stats,
  blackhole/unblackhole identities). It is `multiprocessing.connection`
  HMAC-keyed (`Reticulum.py:365-369`).
- On Linux, unless `shared_instance_type = tcp`, both the data plane and the
  RPC are **abstract UNIX sockets** (`@rns/default`, `@rns/default/rpc`) — the
  configured ports 37428/37429 are inert (`Reticulum.py:736-747`).
- Attacker with rpc_key = control-plane admin (topology recon + routing DoS +
  blackholing); without rpc_key, an attaching process fails RPC auth
  (`AuthenticationError`) — in rnsh practice at the first incoming LINKIDENTIFY,
  because Link code calls `is_blackholed()` then (`Link.py:981`). This is the
  failure mode woody's `rpcKey` derivation exists to prevent
  (`modules/system/reticulum.nix:142-150`).
- Default rpc_key is derived from `storage/transport_identity`'s private key
  (`Reticulum.py:362-363`) — readable by anyone who can read the instance's
  storage dir; an explicit hex `rpc_key` is the stronger choice.
- Data plane (packet relay through the shared instance) has **no auth**;
  protection is localhost/abstract-socket scoping.

## Version sensitivity

All line numbers refer to rns 1.5.7. 1.6.0 (2026-11-07) changes rnsh by one
line (`wants_destination_type`) and shifts `Reticulum.py` RPC lines by ~13
(default key derivation at `:376`). Protocol version rnsh↔rnsh is 1
(`protocol.py:47`); mixed versions are rejected by the handshake.
