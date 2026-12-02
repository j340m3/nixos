# iodine: delegation and the shortest useful tunnel name

Status: current (researched 2026-12-02).

Purpose: choose the DNS name for the Mango's iodine fallback and record what the
delegation must look like. The fleet owns the short domain **`y0u.pw`** for this
purpose. Sources: [iodine README and man page](../sources/dns-tunnel-tools.md)
(quotations below are from those upstream documents unless marked otherwise).

## Why the name matters

iodine puts the tunnel payload in the **leftmost labels of the query name**:

```
<encoded data>.<topdomain>
```

The DNS protocol allows one query per packet and at most 256 characters per
query; each label is at most 63 characters and a hostname is used up to its
255-character limit (the man page: `-M namelen`, default 255, usable range
about 100–255). The topdomain is overhead on **every upstream query**, so the
upstream README says plainly:

> We use a short name for the subdomain, to keep as much space as possible
> available for the data traffic.

and the man page repeats: "Use a short domain name to get better throughput."

The size of the win depends on the upstream encoding, which iodine autodetects:

| encoding | bits per character | notes |
|---|---|---|
| Base32 | 5 | lowest common denominator; "should always work" |
| Base64 | 6 | needs mixed case and `+` in names |
| Base64u | 6 | uses `_` instead of `+` |
| Base128 | 7 | high-byte characters; many resolvers reject it |

At Base32, one character of domain overhead costs 5 bits per query. The
practical comparison for this fleet:

| topdomain | chars | overhead incl. separator | Base32 payload lost/query |
|---|---|---|---|
| `y0u.pw` (apex) | 6 | 7 | ~35 bits ≈ 4.4 bytes |
| `i.y0u.pw` | 8 | 9 | ~45 bits ≈ 5.6 bytes |
| `t.kauderwels.ch` | 16 | 17 | ~85 bits ≈ 10.6 bytes |

The difference between the apex and a one-character subdomain is two
characters (10 bits) per query. That is small next to the protocol's per-query
overhead, but it is free, and it compounds at tens of queries per second.

## Delegation options

iodine needs an **NS delegation** for the topdomain pointing at the server's
name; that name must be an **A record, not a CNAME** (README). The server then
runs `iodined <tunnel-ip> <topdomain>` and answers queries below that zone.

Because `y0u.pw` is dedicated to this fallback, delegate the **apex**:

1. At the registrar, set the domain's nameservers to a name that resolves to the
   iodine host, e.g. `ns1.kauderwels.ch`. This is an out-of-bailiwick NS target,
   so no glue record is required — it resolves through the normal
   `kauderwels.ch` zone.

   The length of that NS name is irrelevant to throughput: only the
   **topdomain** is appended to every query. The NS target is looked up once
   per resolver cache lifetime (a normal `A` query against `kauderwels.ch`) and
   never appears in the tunnel's packets. A short NS name would only shrink
   that one cached delegation answer, so pick a host you already run.
2. Make sure that name has an `A` record (and `AAAA` if the host listens on
   IPv6). Registrars commonly require two nameservers; both may point at the
   same address.
3. Run `iodined` with the topdomain `y0u.pw`.

The man page says the topdomain is "normally a subdomain" but imposes no rule
against the apex: the mechanism is the same zone delegation, done at the
registrar instead of in a parent zone file. The cost is that **nothing else can
live under `y0u.pw`** — every name in the zone belongs to iodine. Keep Tang and
the other fleet names under `kauderwels.ch`, which is already the plan.

If a registrar refuses custom nameservers at the apex (rare), fall back to
`i.y0u.pw` delegated through whatever DNS host serves `y0u.pw`; it costs two
characters per query.

## Server-side checklist

- **Port 53 must be free** on the public interface. `iodined` listens on UDP/53
  by default and also answers TCP. If the host runs a local resolver, either
  bind `iodined` to the public address (`-l`) and keep the resolver on loopback,
  or run it on another port (`-p 5353`) and redirect 53 to it. The NixOS module
  exposes `services.iodine.server.extraConfig` for `-l`/`-p`/`-c`.
- **Open UDP and TCP 53** in the firewall. DNS responses can exceed 512 bytes;
  TCP fallback matters. EDNS0 helps, but some relays strip it.
- **`-c`** disables the client-IP check. It is for DNS server clusters that
  forward from several addresses; do not enable it casually, because it widens
  replay/injection exposure (man page SECURITY).
- **`-n auto`** makes the server return its external IP in NS responses when
  the destination address is not the public one (NAT). Not needed on a VPS
  with a directly bound public IP.
- **Tunnel subnet**: `10.99.0.1/24` (default /27 is small but workable).
- **Containment**: iodine data is **not encrypted**. The man page recommends
  SSH or a VPN inside the tunnel and a firewall that drops everything arriving
  on the tun interface except the SSH/VPN port. The fleet's SSH-on-443 fallback
  is the encryption layer for this tunnel.

## Verification

With the delegation in place, before starting a client:

```sh
dig NS foo123.y0u.pw          # must return the iodine host's NS name
dig TXT z456.y0u.pw           # iodined answers with garbled text
```

The `z`-prefixed query is the server's built-in test hook (README). A cached
negative answer is a common false alarm; retry with a different random label.

## Verdict for the Mango

Use the **apex `y0u.pw`**, delegated at the registrar to the iodine host's
nameserver name. Client command: `iodine -r -P <secret> y0u.pw` (the `-r` forces
DNS mode instead of raw UDP, which is what a filtered captive network needs).
The password is a shared secret: server side in the host's sops file, client
side in the Mango vault (ticket 14). The tunnel is a last-resort transport at
tens of kbit/s; it carries the SSH/SOCKS session, not user traffic directly.
