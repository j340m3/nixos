# Source: Rust and other third-party Reticulum implementations (rsReticulum et al.)

Compiled 2026-11-13 via GitHub API + README fetches.

## The repo the question pointed at

`mmahdavi/rsreticulum` — **does not exist** (GitHub API 404, 2026-11-13).
"rsReticulum" is **`ratspeak/rsReticulum`**:

| Item | Value |
|---|---|
| Repo | <https://github.com/ratspeak/rsReticulum> — 55★, `pushed_at` 2026-11-10, not archived, Reticulum License (c) 2016-2026 Mark Qvist + 2026 Ratspeak LLC |
| Status | self-described **"experimental"** badge; **baseline = Python Reticulum 1.4.2** (complete byte-exact corpus pinned to 1.4.2; RNS 1.5.0 explicitly *not* in the release gate; "current source includes selected later Python compatibility changes; those do not establish complete parity with a later Python release") |
| Tools | `rnsd-rs`, `rnstatus-rs`, `rnpath-rs`, `rnid-rs`, `rnprobe-rs`, `rncp-rs`, `rnodeconf-rs`, **`rnsh-rs`** ("Reticulum shell listener/client", `-l [-a HASH]… [-A|-C] [-- CMD...]` — same flag surface as bundled rnsh) |
| Gaps (README) | `rnx`, `rnir`, `rnpkg`, `rngit`, `git-remote-rns` not implemented; `rncp-rs` listener allowlist caveat ("identification is not required before receiving a pushed file. Do not rely on the allowlist to exclude unidentified senders"); remote path mutations missing; PRs "closed for now until I have time to catch up" |
| rpc_key | README: "Programs use the control port with the instance's RPC key … That key is an admin credential: a program that has it can read the daemon's network state, drop its paths and block identities, so treat it like a password" |
| Interface coverage | TCP client/server, UDP, Auto, Local shared instance, I2P SAM, Pipe, Backbone, serial/KISS/RNode/AX.25 (feature-gated), BLE RNode; Bluetooth Classic RFCOMM not implemented |
| Discovery interop | announces name `rsRNS`; Python Reticulum ≥1.5.5 auto-connects only to Backbone interfaces announced by Python RNS ≥1.5.2, so Python nodes need `autoconnect_unverified_implementations = yes` to auto-connect to it |

## Beechat Reticulum-rs

| Item | Value |
|---|---|
| Repo | <https://github.com/BeechatNetworkSystemsLtd/Reticulum-rs> — 362★, `pushed_at` 2026-11-12, MIT/Apache |
| Shape | protocol library (links, destinations, transport, TCP/serial/Kaonic interfaces) + `reticulum-daemon`; **no shell/remote-exec tooling** (examples only: tcp_client, link_client, kaonic_client) |

## Officially recognized community implementations

The mirror README "Community Implementations" section (fetched 2026-11-13)
lists exactly two as meeting "wire-compatibility, feature parity, security
practices, 18+ months active development": **microReticulum** (C++,
microcontrollers, attermann) and **Reticulum-Go** (quad4.io). rsReticulum and
Reticulum-rs are **not** on the list.

The same README carries a prominent warning about "hastily launched,
incorrect, dubious, directly harmful and, in most cases, entirely
LLM-generated fakes of Reticulum implementations" and points to the manual's
[Brandolini's Reference](https://reticulum.network/manual/brandolinis.html)
chapter; it says maintainers "strongly advise against using any such
'implementation'" outside the recognized list, and that choosing to do so
"translates the responsibility for potential damage … onto yourself".

## rnsh-equivalent status

- **Bundled rnsh (Python) is now first-party and actively maintained inside
  RNS** — there is no "successor" to find; see
  [rnsh-bundled](rnsh-bundled-rnsh.md).
- `rnsh-rs` (rsReticulum) exists with the same CLI but is experimental,
  pinned to a 1.4.2 wire baseline, with author-limited contribution capacity.
- `rnx` (bundled, Python) is a *different* tool: client sends an arbitrary
  command string, listener runs it via `subprocess.Popen(shlex.split(command))`
  (`RNS/Utilities/rnx.py:155-179`) — identity allowlist but **no fixed-command
  restriction**; unsuitable as a borg bridge substitute.
- No official "SSH-like" RNS tool beyond rnsh/rnx; `rngit`/`git-remote-rns`
  (new in 1.5.7) covers Git transport only.
