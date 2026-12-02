# Source: RNS/rnsh security advisories and the Link threat model

Compiled 2026-11-13.

## Advisories / CVEs: none for Reticulum (RNS)

| Check | Result |
|---|---|
| GitHub security advisories for `markqvist/Reticulum` | empty list (API `security-advisories`, 2026-11-13) |
| NVD keyword "reticulum" | exactly 1 CVE: **CVE-2021-29954** — Mozilla **Hubs Cloud "Reticulum"** (an unrelated Mozilla product, proxy SSRF, MFSA 2021-21). Not the Reticulum Network Stack. |
| websearch "Reticulum RNS CVE vulnerability advisory" | no RNS hits |

Conclusion: no published CVEs or advisories against the Reticulum Network
Stack or rnsh as of 2026-11-13. This is absence-of-evidence, not evidence of
absence; the code has never been through a formal audit.

## Link threat model (official manual, `docs/markdown/understanding.md`, fetched 2026-11-13)

Quotes with page anchors:

- **Forward secrecy by default on Links**: "Links additionally offer *Forward
  Secrecy* by default, employing an Elliptic Curve Diffie Hellman key exchange
  on Curve25519 to derive per-link ephemeral keys." (§Introduction)
- **Per-packet ephemeral ECDH** for link-less packets to `single` destinations:
  "A new ephemeral key is used for every packet sent in this way." Group/plain
  destinations "can[not] offer forward secrecy".
- **Initiator anonymity**: link requests carry only a fresh X25519 keypair; "It
  is important to note that this methodology ensures that the source of the
  request does not need to reveal any identifying information about itself.
  **The link initiator remains completely anonymous**." (§Link Establishment
  in Detail). Server→initiator authentication happens because "the destination
  … will send back a packet that proves the authenticity of its identity (and
  the receipt of the link request)": an Ed25519 signature of *link id* + LKr by
  the destination's **original signing key**.
- **Initiator authentication is opt-in and in-band**: "Once the *link* has been
  set up, the initiator can remain anonymous, or choose to authenticate towards
  the destination using a Reticulum Identity. This authentication is happening
  inside the encrypted link, and is only revealed to the verified destination,
  and no intermediaries."
- **Destination hash pins the key**: for `single` destinations "Reticulum will
  automatically append the associated public key as a destination aspect before
  hashing … a given packet is only directed at the destination that holds the
  corresponding private key". Code: `RNS/Identity.py:787-789` — identity hash =
  truncated SHA-256 of the public key bytes. No TOFU on destination hashes;
  public-key substitution requires a 128-bit SHA-256 collision.
- **Trustless transport**: "end-to-end encryption/authentication means
  intermediate nodes cannot read/modify traffic" (networks.md, cited in
  [reticulum-manual](reticulum-manual.md)). The public transport node on woody
  therefore sees only link ids/routing metadata for borg traffic.

### Key-compromise implications (derived from the above)

- Listener identity (borg/nix bridge) private key compromise ⇒ attacker can
  impersonate that destination and accept client links (clients would then run
  the fixed command *there* and could feed data to the attacker's `borg serve`).
- Client identity compromise ⇒ attacker joins the allowlist and can invoke the
  fixed listener command (`borg serve --append-only`) — read access to existing
  backups, but **no arbitrary execution** (with `-C`) and **no deletion**
  (append-only).
- Past-session traffic is not retroactively decryptable from key compromise
  (per-link ephemeral keys, forward secrecy).

## RNS README community-safety posture

The README (fetched 2026-11-13) warns about harmful LLM-generated fake
implementations and directs to Brandolini's Reference — relevant when
evaluating the Rust alternatives (see
[rust-reticulum-implementations](rust-reticulum-implementations.md)).
