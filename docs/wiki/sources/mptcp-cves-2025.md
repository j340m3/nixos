# MPTCP / TCP Multipath CVEs (2025)

Source: compiled from search results (DuckDuckGo/SentinelOne/Red Hat) - see individual source pages for details.

## Recent MPTCP-related CVEs (2025)

### CVE-2025-71144
- **Title/Description**: mptcp: ensure context reset on disconnect(). After commit causing issues, if MPC subflow is in TCP_CLOSE or fell back to TCP at mptcp_disconnect() time, mptcp_do_fastclose() skips setting send_fastclose flag and __mptcp_close_ssk() doesn't reset subflow context. Later connections created with request_mptcp flag and msk-level fallback off (cleared at disconnect) lead to warning in subflow_data_ready() (NULL/warning causing issues). 
- **Component**: Linux kernel MPTCP implementation (net/mptcp)
- **Attack vector**: Local/remote depends on scenario; triggered via MPTCP connections and disconnects. The warning/panic path shown involves sending data after bad state.
- **Requires MPTCP enabled/active?** Yes - affects MPTCP connections (MPC subflow, request_mptcp flag). If MPTCP not used/enabled, not directly exploitable via this path.
- **Affected kernels**: 6.18.0-rc7+ mentioned in trace; fix is in recent kernels (commit referenced). Specific affected ranges need per-distro tracking.
- **Fix/Patch**: Addressed by setting explicit fastclosing flag at fastclose time and checking after mptcp_do_fastclose(). Fixed in upstream commits; distros backport.
- **References**: https://access.redhat.com/security/cve/cve-2025-71144, https://www.cve.org/CVERecord?id=CVE-2025-71144, https://lore.kernel.org/linux-cve-announce/2026011459-CVE-2025-71144-8a18@gregkh/

### CVE-2025-68221
- **Description**: Logic error in MPTCP path manager - inverted WARN_ON_ONCE in mptcp_pm_nl_rm_addr() causes address removal counter updates to only execute in abnormal case (counter==0) while normal removals ignored.
- **Component**: net/mptcp/pm_netlink.c (path manager)
- **Impact**: State/counter inconsistency; not obviously remote RCE from description, more logic bug.
- **References**: https://access.redhat.com/security/cve/cve-2025-68221

### CVE-2025-71126
- **Description**: Deadlock in MPTCP during fallback - when packet scheduler attempts reinjection after receiving MP_FAIL but before infinite map transmitted, creates recursive locking -> kernel deadlock.
- **Component**: net/mptcp
- **Requires MPTCP**: Yes
- **References**: https://www.sentinelone.com/vulnerability-database/cve-2025-71126/

### CVE-2025-40133
- **Description**: Use-after-free in mptcp_active_enable() in net/mptcp/ctrl.c due to concurrency; can crash system on device disconnect, possible kernel info leak.
- **Component**: net/mptcp/ctrl.c
- **References**: https://access.redhat.com/security/cve/cve-2025-40133

### CVE-2025-48008 (F5 BIG-IP specific)
- **Description**: With TCP profile with MPTCP enabled on virtual server, undisclosed traffic causes TMM to terminate (DoS).
- **Note**: Product-specific (BIG-IP), not generic Linux kernel issue in same form.

## Notes
- "New CVE concerning TCP Multipath" in late 2025/early 2026 context - CVE-2025-71144 is a recent one (Jan 2026 announcements appear in some sources). Need to check actual kernel version in use.
- All require MPTCP to be active/enabled and used.
