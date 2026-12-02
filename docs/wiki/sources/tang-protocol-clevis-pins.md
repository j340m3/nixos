# Tang protocol and the clevis Tang pin scripts

Sources read 2026-12-02: `latchset/tang` `doc/tang.8.adoc` (master) and the
clevis pin shell scripts `src/pins/tang/clevis-{encrypt,decrypt}-tang`
(master, fetched as raw text).

## What Tang is

From `tang(8)`:

> Tang is a service for binding cryptographic keys to network presence. It
> offers a secure, stateless, anonymous alternative to key escrow services.

> Instead of storing a symmetric key remotely, the client performs an
> asymmetric key exchange with the Tang server. Since the Tang server doesn't
> store or transport symmetric keys, neither authentication nor encryption are
> required.

Consequences that matter for the Mango design:

- **No TLS and no client authentication are required.** Plain HTTP is the
  normal deployment; clevis only adds optional `cacert`/`cert`/`key` for mTLS.
- **No clock dependency in the protocol**: no `exp`, `iat` or validity fields
  appear in `/adv` or in the JWE header consumed by the pin scripts (see
  below). Time is not part of the binding.
- **Anyone who can reach Tang can decrypt a copy of the JWE.** Authorization is
  entirely network reachability, so `vault.jwe` is a bearer credential when Tang
  is publicly reachable. The Mango reaches Tang directly over HTTPS/443; on loss
  the response is to disable Tang and rotate keys, not to rely on a hidden URL
  ([reachability synthesis](../syntheses/tang-reachability-options.md)).

## REST surface

- `GET /adv` (advertisement: a JWS whose payload is a JWK set),
  `GET /adv/<thumbprint>`, and `GET /version` (server may report
  `features.tang_pub`).
- `POST /rec/<kid>` with `Content-Type: application/jwk+json`: the body is the
  client's ECDH exchange JWK; the reply is the server's exchange JWK (or a
  `tang_pub` object).
- Endpoint prefix `-e`, port `-p` (default 9090), standalone mode `-l`.
  `tangd -l -p 9090` is the systemd-free invocation used by OpenWrt
  ([OpenWrt packages](openwrt-25.12-cryptsetup-tang.md)).

## Key rotation (quoted procedure)

> To rotate keys, first we need to generate new keys in the key database
> directory. […] `jose jwk gen -i '{"alg":"ES512"}' -o $DB/new_sig.jwk` […]
> Next, rename the old keys to have a leading `.` in order to hide them from
> advertisement […] Tang will immediately pick up all changes. No restart is
> required.

> new client bindings will pick up the new keys and old clients can continue to
> utilize the old keys. Once you are sure that all the old clients have been
> migrated […] you can remove the old keys. Be aware that removing the old keys
> while clients are still using them can result in data loss.

HA guidance is **client-side redundancy** (bind to several Tang servers, the
clevis `sss` pin), not key sharing.

## clevis Tang pins are plain shell + jose + curl

Both pins are `#!/bin/bash` scripts of a few hundred lines. They do **not**
need systemd, and they do not need the clevis C code. This is the single most
important finding for ticket 06: the Tang client can be vendored or
reimplemented without porting clevis.

### Decrypt (`clevis decrypt tang < JWE`)

1. Read the JWE compact protected header up to the first `.`, base64url-decode
   it with `jose b64 dec`.
2. Require `clevis.pin == "tang"`; read `epk` (ephemeral public key) and `kid`.
3. If `clevis.tang.adv` is present, check that the key with thumbprint `kid`
   exists in the embedded advertisement (SHA-256 thumbprint, SHA-1 fallback);
   mismatch is a hard error (tamper detection).
4. Read `clevis.tang.url`; optionally `cacert`/`cert`/`key` for mTLS.
5. Generate an ephemeral `ECMR` key on the same curve as `epk`
   (`jose jwk gen`), do `jose jwk exc` with the client key.
6. `POST` that exchange JWK to `$url/rec/$kid` with
   `Content-Type: application/jwk+json` using `curl -sfg`.
7. Verify/locate the server key (reply `tang_pub`, else re-fetch `/adv`), do a
   second `jose jwk exc`, and `jose jwe dec` with the derived key.

Curve sizes seen in practice: EC P-521 (`ECMR`), JWE `alg` = `ECDH-ES`,
`enc` = `A256GCM`.

### Encrypt (`clevis encrypt tang '{"url":…,"thp":…}' < plaintext > JWE`)

1. Fetch `$url/adv/$thp` (or use a pinned `thp` / `adv` object/file for offline
   or automated provisioning).
2. Verify the advertisement JWS signature with the verify-use keys
   (`jose jws ver`), then apply the trust policy: prompt with the signing-key
   thumbprints, require a matching `thp`, or skip with `-y`.
3. Select the `deriveKey` JWK, compute `kid` as its **SHA-256 JWK thumbprint**
   (SHA-1 fallback for very old servers), and build the protected header:
   `{"alg":"ECDH-ES","enc":"A256GCM","clevis":{"pin":"tang","tang":{"url":…,
   "adv":<JWK set>}}}`.
4. `jose jwe enc` with that key.

The advertisement (including its thumbprint) is **embedded in the JWE header**,
so a decrypting client can detect a swapped server key; but the server still
must be reachable to perform the exchange. Encryption can therefore be done
offline or on a workstation, decryption cannot.

## What this implies for an OpenWrt client

- Dependencies of the pins: `jose` (CLI), `curl`, `bash` (arrays, here-strings,
  `read -d`). All are available for `mipsel_24kc`
  ([OpenWrt packages](openwrt-25.12-cryptsetup-tang.md)).
- The pins are GPL-3.0-or-later; vendoring them into the router image is a
  licensing choice, not a technical blocker.
- The archived WG-only option bound curl to `wg0` with `curl --interface if!wg0`
  (curl(1): "Interface name. If the provided name does not match an existing
  interface, curl returns with error 45"). The v1 direct-HTTPS client does not
  bind an interface; it validates the HTTPS certificate and pins `thp`.
