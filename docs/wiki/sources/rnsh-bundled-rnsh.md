# Source: rnsh — archived GitHub repos vs. the rewritten, bundled rnsh (rns)

Compiled 2026-11-13. Answers "is rnsh dead because the repo is archived?"

## Provenance

| Item | Value |
|---|---|
| Archived repo (fork of acehoss original) | <https://github.com/markqvist/rnsh> — `archived: true`, last push 2026-04-26 (`pushed_at`), API checked 2026-11-13 |
| Original repo | <https://github.com/acehoss/rnsh> — also `archived: true`, last push 2026-10-27 |
| rnsh merged into RNS itself | first commit touching `RNS/Utilities/rnsh` in the mirror: 2026-04-28 ("Cleanup"); commits continued to at least 2026-11-01 ("Added basic destination type filtering") — GitHub commits API for path `RNS/Utilities/rnsh`, 2026-11-13 |
| Bundled version checked | rns 1.5.7 sdist (sha256 `2bb48232…dd879`) and 1.6.0 sdist (sha256 `aa99d550…6e5e4d`, uploaded 2026-11-07) |
| Console script | `setup.py:186` — `'rnsh=RNS.Utilities.rnsh.rnsh:main'` ships an `rnsh` binary in the `rns` PyPI package |
| License of bundled rnsh | **Reticulum License** (header of every `RNS/Utilities/rnsh/*.py`): "Based on the original rnsh program by Aaron Heise (@acehoss) … included in RNS under the Reticulum License"; the archived repos are MIT |
| Official manual | `docs/markdown/using.md` §"The rnsh Utility" (fetched 2026-11-13) documents rnsh as first-party, incl. `-l -a <hash>` allowlists |

Key fact: the **deployed rnsh is not the archived repo**. nixpkgs rns 1.5.7 (and the
RNS package generally) ships a **rewritten** rnsh: new argparse CLI (`-C`,
`-A`, `-s`, `-m`, `-w`), asyncio-based session layer, restructured into a
`RNS/Utilities/rnsh/` package (`initiator.py`, `listener.py`, `session.py`,
`process.py`, `protocol.py`, `retry.py`, `args.py`). The archived acehoss
codebase used docopt and a different structure. Marking the archived repo
"stale" therefore has **no bearing** on the code actually deployed on woody
(`rnshPatched` patches `RNS/Utilities/rnsh/initiator.py` of the bundled copy).

## 1.5.7 → 1.6.0 rnsh delta (verified by diff, 2026-11-13)

Only `initiator.py` changed: one line added —
`_reticulum.wants_destination_type(f"{rnsh.APP_NAME}")` (ties into 1.6.0's new
destination-type filtering). No security-relevant delta; `Reticulum.py` RPC
code moved by a few lines only (rpc default key derivation now at
`Reticulum.py:376`).

## Stale references in the mirror README

`README.md` of `markqvist/Reticulum` still links rnsh to
<https://github.com/acehoss/rnsh> (lines ~187 and ~319) — stale; the tool now
lives at `RNS/Utilities/rnsh` and is documented in the manual
([rns-readme](#) fetched 2026-11-13).

See [rnsh listener semantics](../concepts/rnsh-listener-security.md) for the
code-level security analysis.
