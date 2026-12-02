# Source: RNS shared instance — data plane, control port, rpc_key

Code facts from the rns 1.5.7 sdist (sha256 `2bb48232…dd879`), spot-checked
against 1.6.0. Compiled 2026-11-13. Line numbers are 1.5.7 unless noted.

## Provenance

| Item | Value |
|---|---|
| Artifact | <https://pypi.org/pypi/rns/1.5.7/> sdist |
| Files | `RNS/Reticulum.py`, `RNS/Interfaces/LocalInterface.py`, `RNS/Link.py`, `RNS/Transport.py`, `RNS/vendor/platformutils.py` |

## Verified facts (code)

### Binding: on Linux the ports in the config are usually NOT bound

| Fact | Location |
|---|---|
| `use_af_unix()` returns True on Linux **and** Android | `RNS/vendor/platformutils.py:59-61` |
| `use_af_unix` defaults False, then: on AF_UNIX platforms set True unless `shared_instance_type = tcp` | `Reticulum.py:305`, `736-738` |
| With AF_UNIX, `shared_instance_type = tcp` resets it; `local_socket_path` defaults to `"default"` | `Reticulum.py:743-747` |
| Data plane (shared instance): `LocalServerInterface` with `socket_path` → abstract socket `\0rns/<path>`, else TCP bind **`127.0.0.1`** | `Reticulum.py:402`, `LocalInterface.py:366-368`, `388-389` |
| Control plane (RPC): `\0rns/<socket_path>/rpc` (AF_UNIX) or `("127.0.0.1", instance_control_port)` (AF_INET) | `Reticulum.py:355-359` |
| Config keys: `shared_instance_port`, `instance_control_port`, `shared_instance_type = tcp\|unix`, `instance_name`, `rpc_key` (hex bytes) | `Reticulum.py:481-507`, default-config comment `2230-2253` |

Consequence for the audited setup (woody's conf sets
`shared_instance_port = 37428`, `instance_control_port = 37429` but no
`shared_instance_type = tcp`): on Linux the actual sockets are the **abstract
UNIX sockets `@rns/default` (data) and `@rns/default/rpc` (control)**; the
configured TCP ports are inert. Abstract-namespace sockets have no filesystem
permission checks — any local process can *connect* to both. (This matches the
"any local user can connect to @rns/default" note in
[syntheses/borg-over-reticulum.md](../syntheses/borg-over-reticulum.md).)

### rpc_key and the RPC surface

| Fact | Location |
|---|---|
| `rpc_key` parsed from config as hex bytes; invalid → falls back to default | `Reticulum.py:501-507` |
| Default rpc_key = `full_hash(private key of the identity persisted at `<configdir>/storage/transport_identity`)` | `Reticulum.py:362-363`; `Transport.py` `start()` loads/creates `storage/transport_identity` |
| RPC listener = `multiprocessing.connection.Listener(rpc_addr, authkey=rpc_key)` — stdlib HMAC challenge-response; wrong key ⇒ client-side `multiprocessing.connection.AuthenticationError` | `Reticulum.py:365-369`, `1437` |
| RPC surface (server side, `rpc_loop`): read `path_table`, `interface_stats`, `rate_table`, `next_hop*`, timeouts, link counts, `packet_rssi/snr/q`, `profiling_results`, `blackholed_identities`, `is_blackholed`; **manage** `attach_interface`, `detach_interface`, `reload_interface`; **drop** `path`, `all_via`, `announce_queues`; `blackhole_identity` / `unblackhole_identity`; destination/identity data retain flags | `Reticulum.py:1370-1431` |
| Where attaching instances *call* RPC: every call site checks `is_connected_to_shared_instance` first | `Reticulum.py:1990-2039` etc. |
| `is_blackholed()` is called by Link code on **every incoming LINKIDENTIFY** (peer identification over a link) | `Link.py:981` (context `969-990`) |

Which binaries drive it (all via `RNS.Reticulum(...)` connecting to the shared
instance, RPC transparently when `is_connected_to_shared_instance`):
`rnstatus` (`attach/detach/reload_interface`, `get_interface_stats` —
`rnstatus.py:181-201`, `399`), `rnpath` (`drop_path`, `drop_all_via`,
`drop_announce_queues`, `blackhole_identity`, path/rate tables —
`rnpath.py:216-427`), plus every RNS-based program attached to the instance
(rnsh listeners, rnsd, rncp, rnid) because the Link layer itself calls
`is_blackholed` on incoming identifications (`Link.py:981`).

### Attack-model summary (derived from the code above)

1. **With rpc_key** = full control-plane admin of the shared instance: read
   topology (path/rate tables, interface stats), detach/reload interfaces
   (DoS the transport node), drop paths / announce queues (routing DoS),
   blackhole arbitrary identities. No data-plane key forgery, no command
   execution, no packet injection *through the RPC*.
2. **Without rpc_key**: RPC client cannot authenticate
   (`multiprocessing.connection.AuthenticationError`); any attaching instance
   lacking the key dies on its first RPC (in practice the first incoming
   LINKIDENTIFY → `is_blackholed` → exception → "Protocol error" observed by
   rnsh clients — exactly the failure woody's module comment describes,
   `modules/system/reticulum.nix:142-149`).
3. **Data plane has no auth**: any local process connecting to
   `@rns/default` (or `127.0.0.1:37428` if `shared_instance_type = tcp`) can
   feed packets into / receive packets from the instance as an interface.
   Localhost-scoped, same trust level as local loopback access.
4. **Default rpc_key derivation** means anyone who can *read* the shared
   instance's `storage/transport_identity` file can compute the RPC key
   without the config. Explicit `rpc_key` (woody: sha256-derived, config
   0640 root:reticulum) removes that dependency.

### Version sensitivity

- 1.6.0 shifts these lines: rpc default key `Reticulum.py:376`, listener `:379`.
- rsReticulum (Rust) documents the same model and calls rpc_key "an admin
  credential … treat it like a password" — see
  [rust implementations](rust-reticulum-implementations.md).
