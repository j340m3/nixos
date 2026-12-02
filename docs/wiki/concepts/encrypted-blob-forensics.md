---
status: current (researched 2026-10-17)
sources: sources/sops.md (aes/cipher.go IV stash), sources/sops-nix.md; incident: 2026-10, `secrets/hosts/mrpotatohead/secrets.yaml` vs `secrets/hosts/buzz/secrets.yaml` (git 2026-07-20, commits 2208845/0ef7bdb/0de41f3)
topic: what diffing two sops-encrypted blobs can and cannot tell you
---

# Encrypted blob forensics (sops YAML)

Written after the 2026-10 incident where mrpotatohead's `secrets.yaml` turned out to be a copy of buzz's (identical nebula self cert+key → mesh identity confusion). The initial read of the encrypted blobs was partly mis-derived; this page pins down exactly what each field comparison proves. Verified against sops `aes/cipher.go` and the actual repo blobs (metadata only — no decryption needed for any of this).

## What an `ENC[]` value contains

`ENC[AES256_GCM,data:<b64>,iv:<b64 32 B>,tag:<b64 16 B>,type:str]` — `data` = ciphertext **without** tag; `iv` = 32-byte nonce; `tag` = GCM auth tag = f(dataKey, iv, aad=key-path, plaintext). Length of `data` ≈ length of plaintext (GCM is a stream mode).

## The one mechanism that makes this readable: sops' IV stash

`aes/cipher.go`: `Cipher.stash` maps `{plaintext, additionalData}` → IV. `Decrypt` populates it from the loaded file's own IVs; `Encrypt` **reuses** a stashed IV when the same `(plaintext, key-path)` is re-encrypted in the same process, else rolls a fresh random IV. Verbatim purpose comment: *"so that the ciphertext doesn't change when decrypting and reencrypting the same values."* Consequences:

- Two **independent** `sops -e` runs on identical plaintext → different random IVs (fresh process, empty stash).
- A **single-process decrypt→re-encrypt** (`sops rotate -i`, `sops edit`) → unchanged values keep their original IV even if the data key changes.
- The `mac` (AAD = `lastmodified`) and `lastmodified` always differ between any two saves — never forensic signals.

## Decision table (comparing value V in file A vs file B, same key path)

| observation | conclusion |
|---|---|
| iv equal | A and B share plaintext-lineage: the newer file was produced by a single-process decrypt→re-encrypt (rotate/edit/updatekeys-style) of the other's tree, and at that moment the plaintexts of V were **identical** (stash key includes plaintext; a different plaintext would have missed the stash and drawn a fresh IV) |
| iv equal, data equal, tag equal | same plaintext **and** same data key (values untouched; consistent with `updatekeys`/plain re-save) |
| iv equal, data differs (same length), tag differs | plaintexts equal at re-encrypt time but **data key was rotated** (`sops rotate`-style: new key, stash IV reuse; tag must differ — equal key+iv+plaintext reproduces the same tag, so tag inequality is implied by key inequality, not extra evidence) |
| iv differs, data same length | independent encryptions of values with equal-length plaintexts (possibly identical content — undecidable from the blob) |
| iv differs, data/tag equal | impossible for the same key path under GCM with distinct IVs (would indicate tampering with the metadata) — treat as a red flag |
| different `sops.age` recipient sets | which identities wrapped each file's data key; shared recipients across files tell you admin access is common, not that contents match |
| wrapped `enc:` blocks differ (same recipient) | meaningless: age wrapping is randomized (ephemeral X25519), so re-wrapping even an identical data key gives different bytes |
| ciphertext length | plaintext byte length (e.g. 404 b64 chars ≈ 303 B nebula cert; 172 ≈ 129 B key) |

## Incident readout (mrpotatohead vs buzz, both files as of 2026-10)

All five values (`nebula/self_crt`, `nebula/self_key`, `remotebuild/key`, `remotebuild/pub`, `radicle/private`): **iv equal, data differs, tag differs, lengths equal**; mac iv/data/tag all differ; three shared admin recipients + one different host-specific recipient each (`age1zl33…` = `server_mrpotatohead`, `age1kugd…` = `server_buzz` per `.sops.yaml`); sops `version` 3.13.1 vs 3.11.0.

Verdict, mechanically: mrpotatohead's file descends from buzz's tree via a single-process re-encrypt that rotated the data key (row 3), with **no value changed since** (all five IVs still match — any edited value would have a fresh IV). So the plaintexts — including buzz's nebula cert/key — carried over into mrpotatohead's file. Consistent with git: both files changed on 2026-07-20 (`2208845 "switching to host ssh key"`, `0ef7bdb "rotating keys"`); the version bump came from a newer sops binary. Direction (which file is the copy) is not decidable from blobs alone — git history decides.

## What blob forensics CANNOT tell you

- The secret contents (only lengths; and with a data-key change, not even that plaintexts are *currently* equal — only that they were equal at lineage time).
- The data key relationship (sops never exposes the raw data key; wrapped blocks are opaque and randomized).
- Whether the files were "the same file" in git terms vs independently re-derived.

## Reproducing (metadata only)

Load with `yaml.safe_load`, walk non-`sops` keys, regex `ENC\[(\w+),data:([^,]*),iv:([^,]*),tag:([^,]*),type:(\w+)\]`, compare `iv`/lengths/equality booleans per path; print nothing but booleans/lengths. The comparison in this page was produced that way; no decryption required.

## Guard for this repo

Never create a host file by copying another host's `secrets.yaml` and re-encrypting in place — that preserves the source's *values* (IVs prove it later, behavior betrays it immediately on nebula). Bootstrap from an empty/edited plaintext, or run the rotation scripts, whose decrypt→`sops -e` in a **separate process** always rolls fresh IVs (that's also why script output never shows the row-1/3 signatures).
