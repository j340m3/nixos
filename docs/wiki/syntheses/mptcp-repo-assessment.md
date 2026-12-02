# MPTCP NixOS repo assessment

## Repo state
- This is a NixOS flake repo (flake.nix present) with many hosts under modules/hosts/.
- No references to `mptcp` found in .nix files (grep returned nothing).
- Hosts use various kernels: some `linuxPackages_cachyos-lto` (rex/woody), `linuxPackages_cachyos-lts` (lenny), `linuxPackages_zen` (zurg), custom RP kernel for slinky, nixpkgs defaults likely elsewhere.

## Default MPTCP behavior (general)
- MPTCP support built into kernels since 5.6+. 
- **Default is typically OFF** in most distributions - MPTCP is not enabled by default; users/applications must opt in. The sysctl `net.mptcp.enabled` is often 0 by default.
- However, some kernels/configs may differ. Also enabling requires both kernel support and sysctl enabled.

## Recommended next steps for this repo
1. **Identify kernel versions per host**: check `boot.kernelPackages` for each host. Hosts using recent kernels (cachyos, zen) from nixpkgs-unstable likely have CONFIG_MPTCP=y; check if MPTCP is enabled by default in those builds.
2. **Check if MPTCP is enabled anywhere**: search for `boot.kernel.sysctl` entries with mptcp, or `boot.kernelParams` with mptcp. None found currently - so likely not explicitly enabled.
3. **Verify on running hosts**: for each host, run `uname -r`, `sysctl net.mptcp.enabled 2>&1`, `cat /proc/net/mptcp 2>&1`, `ss -M 2>&1`. If any show MPTCP enabled or active, investigate.
4. **If concerned about CVE-2025-71144 and others**: these require MPTCP to be active/enabled. Since not explicitly enabled and defaults are usually off, most hosts likely **not vulnerable** to exploitation requiring active MPTCP. However, kernel support present means patch level matters - ensure kernels are up to date.
5. **Mitigation if needed**: add `boot.kernel.sysctl."net.mptcp.enabled" = 0;` or `boot.kernelParams = [ "mptcp.disabled=1" ];` in host configs. Or disable in kernel config via packageOverrides if using custom kernel.

## Quick check commands for hosts
```bash
uname -r
sysctl net.mptcp.enabled net.mptcp.mptcp_enabled 2>&1
zgrep MPTCP /proc/config.gz 2>&1 | head -5
```
