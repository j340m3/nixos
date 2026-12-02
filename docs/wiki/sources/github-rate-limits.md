# GitHub rate limits & how Nix consumes them

Status: current (researched 2026-10-17)

Sources:
- GitHub REST API docs: "Rate limits for the REST API"
  (https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api,
  API version 2022-11-28).
- Nix fetcher source: `src/libfetchers/github.cc` (NixOS/nix master, read
  2026-10-17), `src/libutil/configuration.cc` (`!include` directive).
- Nix manual (nix 2.34.9 doc bundle): `access-tokens` setting.
- NixOS/nix issue #4653 ("API rate limited when updating flakes") — the
  canonical fleet symptom.

## Primary limits

- Unauthenticated REST API: **60 requests per hour**, associated with the
  *originating IP address*, not the user (docs "Primary rate limit for
  unauthenticated users"). Anything behind one NAT (office, home LAN, VPS
  provider egress) shares one 60/h bucket.
- Authenticated (PAT / OAuth / app): **5,000 requests per hour** per token
  (15,000 for GH Enterprise Cloud orgs). Exceeding yields `403`/`429` with
  `x-ratelimit-remaining: 0`; body `"API rate limit exceeded for <IP> ..."`.

## What a Nix `github:` fetch actually requests (github.cc)

Two distinct hosts, two different limiters:

1. **Ref resolution — `https://api.github.com/repos/<owner>/<repo>/commits/<ref>`
   (github.cc:415).** Invoked whenever the input has a ref (e.g.
   `github:owner/repo` or `github:owner/repo/main`) and no immutable rev. This
   IS the REST API → counts against the 60/h-per-IP core limit.
   `x-ratelimit-limit: 60` confirmed in NixOS/nix#4653 for the `/commits/`
   ref-resolution path.
2. **Tarball download.** Without a token: `https://github.com/<owner>/<repo>/archive/<rev>.tar.gz`
   → redirects to `codeload.github.com` — *not* the REST API, effectively not
   subject to the 60/h limit (source comment github.cc:439-441: "If we have no
   auth headers then we default to the public archive urls **so we do not run
   into rate limits**"). With a token present, Nix switches to
   `https://api.github.com/repos/<owner>/<repo>/tarball/<rev>` (needed for
   fine-grained PATs which don't work on the archive endpoint; also used by
   `fetchFromGitHub` for private repos — nixpkgs commit `0e09a4b`).

So the hourly autoUpgrade rate-limit pressure is dominated by (#1) ref
resolutions of any unlocked input, multiplied by every `github:` input in the
flake, on every host behind the same IP.

## Token plumbing (`access-tokens`)

- Setting: `access-tokens` = space-separated `host=token` pairs
  (prefix-match allows `github.com/org=token`). Default: empty (nix 2.34.9
  manual conf-file).
- Sent as `Authorization: token <PAT>` header on **both** the API ref
  resolution and the API tarball URL (github.cc `accessHeaderFromToken`,
  `makeHeadersWithAuthTokens`).
- nix.conf supports the `!include <path>` directive; `!include` differs from
  `include` by **ignoring a missing file** (libutil/configuration.cc:142–160).
  An including file is resolved relative to its parent path. This is the
  standard trick for machine-local secret config rendered at runtime.
- Caching interacts: `tarball-ttl = 3600` (default) caches resolved tarballs
  for 1 h, but `system.autoUpgrade` for flake configs injects `--refresh`
  (nixpkgs `tasks/auto-upgrade.nix` 217–229: flake mode ⇒ flags
  `[ "--refresh", "--flake <uri>" ]`), which bypasses the TTL and re-resolves
  every input each run.

## Best practices (for a fleet)

- Dedicated no-scope PAT (public-data only) rather than a user token — minimal
  blast radius (NixOS/nix#4653 thread, gberche-orange); tokens are config-side
  secrets, deliver via sops, not as nix.conf literals in git.
- Unlocked inputs on branch refs are the API-call multiplier; pin `rev`=40-char
  where possible — a locked rev skips the ref-resolution API call entirely.
- Fleet scale math (hourly `--refresh`, follows-dedup, per-IP vs per-token
  buckets): `concepts/host-baseline.md`.
