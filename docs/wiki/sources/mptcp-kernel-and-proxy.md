# Kernel MPTCP and the VPS-side TCP proxy

Primary sources read 2026-12-02:

- Linux kernel docs, `Documentation/networking/mptcp.rst` and
  `mptcp-sysctl.rst` (docs.kernel.org, tree tagged 7.4.0-rc5).
- `net/mptcp/sched.c` at torvalds/linux `master` (scheduler registry).
- mptcp.dev (project site, concepts and FAQ).
- HAProxy 3.2 configuration manual (address formats).
- `ip-mptcp(8)` man page (endpoint flags).

## Transport model

- MPTCP is "an extension to the standard TCP" (RFC 8684). A socket created with
  `IPPROTO_MPTCP` (262) starts one **subflow**; more subflows are negotiated
  later. If the peer or a middlebox does not answer with MPTCP options, the
  connection **falls back to plain TCP**.
- **There is no UDP equivalent.** The socket API is `SOCK_STREAM` only; UDP,
  ICMP and WireGuard are not carried by an MPTCP connection. This is the single
  most important fact for the travel-router question: MPTCP can only be the
  transport for a *TCP proxy*, never for "the uplink".
- Applications must opt in: `IPPROTO_MPTCP`, `mptcpize` (LD_PRELOAD),
  `mptcpify` (eBPF), or `GODEBUG=multipathtcp=1` for Go.
- Path management: in-kernel (`ip mptcp endpoint`) or userspace (`mptcpd`,
  netlink). Endpoint flags are `signal`, `subflow`, `backup`, `fullmesh`,
  `laminar` (`ip-mptcp(8)`).

## Scheduler reality

- `net.mptcp.scheduler` selects the packet scheduler; default is `"default"`.
  `net.mptcp.available_schedulers` lists registered ones.
- In `net/mptcp/sched.c` mainline registers **only** `mptcp_sched_default`
  (`mptcp_sched_init` registers that one ops struct); additional schedulers are
  loadable modules or BPF. OMR's BLEST/ECF/overflow schedulers are therefore
  add-ons, not stock behaviour.
- `net.mptcp.stale_loss_cnt` (default 4) is "the number of MPTCP-level
  retransmission intervals with no traffic and pending outstanding data on a
  given subflow required to declare it stale. The packet scheduler ignores stale
  subflows" — this is the kernel's only built-in latency/loss heuristic, and it
  is coarse.

## Sysctls that matter on hostile networks

From `mptcp-sysctl.rst`, all per-namespace:

| sysctl | default | meaning |
|---|---|---|
| `enabled` | 1 | allow MPTCP sockets at all |
| `path_manager` | `kernel` | `kernel` or `userspace` |
| `scheduler` | `default` | packet scheduler name |
| `stale_loss_cnt` | 4 | intervals before a subflow is ignored |
| `blackhole_timeout` | 3600 s | how long MPTCP is disabled on a socket after a middlebox silently swallows multipath traffic; grows exponentially on repeats |
| `syn_retrans_before_tcp_fallback` | 2 | SYN retransmits with MP_CAPABLE before dropping the option |
| `close_timeout` | 60 s | keep a socket after its last subflow dies |
| `add_addr_timeout` | 120 s | ADD_ADDR retransmit cap |
| `checksum_enabled` | 0 | DSS checksum off by default |

The existence of `blackhole_timeout` is an admission that MPTCP **does** get
silently blackholed by middleboxes; OMR's FAQ says the same in operational
terms ("MPTCP is filtered somewhere on the network… disable ShadowSocks and
enable Glorytun UDP or MLVPN").

## Server-side proxying

A TCP proxy is what turns a multipath *transport* into a multipath *uplink*:

1. the router's proxy client opens an MPTCP socket to the VPS over all WANs;
2. the VPS proxy accepts it and opens ordinary TCP to the destination;
3. the client must also use MPTCP sockets locally (transparent redirect into an
   MPTCP-capable proxy client).

Concrete server pieces:

- **HAProxy** accepts an address prefix `mptcp@<addr>[:port]`, `mptcp4@`,
  `mptcp6@` which "force[s] … socket type and transport method … 'stream', with
  the MPTCP protocol". The same address grammar is used by `bind` and `server`
  lines, so one HAProxy can listen multipath and dial plain TCP.
- **Shadowsocks-libev / shadowsocks-rust** built with MPTCP support (OMR's
  patch) gives the same shape with encryption; the OMR UI exposes it as
  "Enable MPTCP" per instance.
- **`mptcpize run <proxy>`** is the zero-code variant for a legacy TCP proxy on
  the router side.

Limits of the design, all direct consequences of the transport model:

- UDP and WireGuard bypass the proxy unless a separate UDP relay is deployed;
  OMR does exactly that (glorytun for UDP/ICMP).
- Encrypting the proxy re-adds per-packet crypto on the router; leaving it
  plaintext means the VPS path sees cleartext LAN traffic.
- The router kernel must have `CONFIG_MPTCP` and `ip mptcp`. OpenWrt 25.12
  generic config has `# CONFIG_MPTCP is not set` (see
  [openwrt-25.12-mt76x8](openwrt-25.12-mt76x8.md)), so this is a custom-kernel
  feature on the Mango.
- Attack surface: the MPTCP stack has had a steady stream of 2025 fixes
  (scheduler/fallback deadlock, path-manager UAF, disconnect state bugs) — see
  [mptcp-cves-2025](mptcp-cves-2025.md). Enabling it exposes `net/mptcp` to
  whatever the hotel network sends.

## Relevance

MPTCP + TCP proxy is the lowest-CPU way to aggregate **TCP** when the router
already has an MPTCP kernel, and it has real production tooling (HAProxy,
Shadowsocks, OMR). It is not an architecture for "one uplink": it is the TCP
half of OMR, and OMR itself still needs a second tunnel for UDP and WireGuard.
