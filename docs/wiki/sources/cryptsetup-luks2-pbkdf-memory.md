# cryptsetup 2.8 LUKS2 PBKDF memory and key wiping

Facts read 2026-12-02 from the cryptsetup **v2.8.0** source tree
(`gitlab.com/cryptsetup/cryptsetup` tag `v2.8.0`; GitHub mirror
`mbroz/cryptsetup`) — the version OpenWrt 25.12 ships.

## Compiled defaults (`configure.ac`)

```
CS_STR_WITH([luks2-pbkdf],            …, [argon2id])
CS_NUM_WITH([luks1-iter-time],        …, [2000])      # ms
CS_NUM_WITH([luks2-iter-time],        …, [2000])      # ms
CS_NUM_WITH([luks2-memory-kb],        …, [1048576])   # 1 GiB
CS_NUM_WITH([luks2-parallel-threads], …, [4])
CS_NUM_WITH([luks2-keyslot-cipher],   …, [aes-xts-plain64])
```

OpenWrt passes no override, so a LUKS2 `luksFormat` targets **argon2id, 1 GiB
memory, 4 threads, 2 s**. On a 128 MB router that is not survivable as-is.

## The runtime adjustment (this is the part that saves the device)

`lib/utils_pbkdf.c`, `pbkdf_adjusted_phys_memory_kb()`:

```c
memory_kb = crypt_getphysmemory_kb();
if (memory_kb < (128 * 1024) || memory_kb > UINT32_MAX)
        return DEFAULT_LUKS2_MEMORY_KB;      /* bogus value -> 1 GiB default */
memory_kb /= 2;                              /* never more than half of RAM */
if (memory_kb < (2 * 1024 * 1024) && !crypt_swapavailable()) {
        free_kb = crypt_getphysmemoryfree_kb() / 2;
        if (free_kb > (64 * 1024) && free_kb < memory_kb)
                return free_kb;              /* half of free RAM, > 64 MB */
}
return memory_kb;
```

On the Mango (128 MB, no swap): `128/2 = 64 MiB`, the free-memory branch needs
> 64 MB free and cannot trigger, so the benchmarked memory cost is capped at
**64 MiB — half of RAM**. Formatting with defaults therefore *works* but sets a
keyslot that needs 64 MiB at every unlock, next to a running WiFi stack. The
header remembers the cost, so it cannot be lowered later without
`luksConvertKey`.

The man page gives the escape hatch explicitly:

> If you do not want to use benchmark and want to specify all parameters
> directly, use `--pbkdf-force-iterations` with `--pbkdf-memory` and
> `--pbkdf-parallel`. […] Use only in specific cases, for example, **if you
> know that the formatted device will be used on some small embedded system**.

Limits (same man page): Argon2 memory cost minimum **32 KiB**, maximum 4 GiB;
minimum iteration count **4**; `--pbkdf-parallel` 1–4 and clamped to online
CPUs. PBKDF2 (LUKS1) has no memory cost — the fallback for very small boards.

## Wiping key material

- `cryptsetup close <name>`: "Removes the existing mapping and **wipes the key
  from kernel memory**." (cryptsetup(8), CLOSE)
- `luksSuspend`: "wipes the encryption key from kernel memory" while keeping
  the mapping; `luksResume` re-reads the passphrase.
- LUKS2 locking uses `/run/cryptsetup` (compiled `--with-luks2-lock-path`);
  the directory must exist with the right ownership at boot.
- `luksFormat` reads the volume key from the kernel RNG; on a freshly booted
  embedded device without entropy sources this can block with `--use-random`
  (the default is `/dev/urandom`, documented as the low-entropy risk).

## Costs that are *not* in the man page

- RSS of the `cryptsetup` process on `mipsel_24kc` is **unmeasured**. Its
  installed size is 625 KB; a 3–8 MB RSS estimate is inference, not a
  measurement. The only RAM figure that can be stated exactly is the Argon2
  memory cost chosen at format time.
- dm-crypt itself is kernel-side and KB-scale per mapping; throughput of
  aes-xts on the MT7628 (no AES instructions) is unmeasured. The 100 Mbit
  uplink makes disk throughput secondary for this use case.
