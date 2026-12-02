# MPTCP enablement: defaults, checking, disabling

## Is MPTCP enabled by default in Linux kernel?
- MPTCP support was added in kernel 5.6. 
- **Default state depends on kernel config and distro**. 
- In upstream Linux, MPTCP is typically built as part of the kernel (CONFIG_MPTCP=y) in many distributions, but **net.mptcp.mptcp_enabled sysctl is often disabled by default** in practice for some distros/configs? Or enabled? 
- Common guidance: MPTCP is not enabled by default in most Linux distributions; you must enable it via sysctl or applications must request it. Also some distros ship with it disabled for security/stability.
- The sysctl is `net.mptcp.enabled` in newer kernels? Or `net.mptcp.mptcp_enabled`? Historically `net.mptcp.mptcp_enabled` existed; in recent kernels the interface changed. Need to be precise.

From kernel docs/common usage:
- Kernel config: `CONFIG_MPTCP=y` builds support
- Sysctl: `net.mptcp.enabled` (integer) - 0 disabled, 1 enabled. Default is often 0 in many distros. 
- Also `net.mptcp.checksum_enabled`, etc.
- Some sources say "MPTCP is disabled by default in the Linux kernel" - need to verify.

Also check: in NixOS, kernel config is controlled by nixpkgs; default kernel may have MPTCP built-in.

## How to check if MPTCP is active/enabled on a running system
```bash
# Check sysctl
sysctl net.mptcp.enabled  # newer kernels
sysctl net.mptcp.mptcp_enabled  # older
# Check if MPTCP sockets exist
cat /proc/net/mptcp  # if available (kernel 5.6+ with MPTCP)
# Check with ss
ss -M  # shows MPTCP connections
```
Note: /proc/net/mptcp exists when MPTCP is enabled and in use; availability varies.

## How to disable MPTCP on NixOS
Options:
1. **Kernel boot parameter**: `mptcp.disabled=1` (if supported by kernel)
2. **Sysctl**: set `net.mptcp.enabled = 0` (or mptcp_enabled=0). In NixOS: `boot.kernel.sysctl = { "net.mptcp.enabled" = 0; };`
3. **Kernel config**: disable CONFIG_MPTCP entirely (rebuild kernel) - more invasive, not typical for homelab

Also note: disabling via sysctl prevents new MPTCP connections; existing may be affected.

References:
- Linux kernel MPTCP docs: https://www.kernel.org/doc/html/latest/networking/mptcp.html
- NixOS manual: boot.kernel.sysctl, boot.kernelParams
