# travelmate (OpenWrt travel-router uplink manager)

Source: `openwrt/packages` branch `openwrt-25.12`, `net/travelmate`
(`Makefile` + `README.md`), read 2026-12-02. Version **2.4.9-r7**;
master/3.x is a different (ucode) implementation and is *not* what 25.12 ships.

## Packaging

`DEPENDS:=+iwinfo +jshn +jsonfilter +curl +ca-bundle +rpcd +rpcd-mod-rpcsys`,
`PKGARCH:=all` (shell/ucode-free, arch-independent). Compiled size 21.4 KB on
mipsel_24kc. Optional runtime bits named in the README: a `wpad` variant, and
`wireguard`/`openvpn` for the VPN hook.

## What it does

- Provides an **uplink** (STA) to a hotel/hotspot AP and keeps the router as the
  AP for clients: firewall zones, metrics, interface config are managed.
- README, "best practice": *"configure your AP on a different radio than the
  uplink whenever your router has more than one. Sharing a single radio between
  AP and uplink works, but costs a noticeable amount of throughput."*
- Automatic addition of **open** uplinks (`trm_autoadd`, list capped by
  `trm_maxautoadd`, default 5), SSID filtering (`trm_ssidfilter`), MAC
  randomisation per uplink (`trm_randomize`), proactive switch to a
  higher-priority uplink, subnet-conflict check against LAN.
- Captive-portal detection via heartbeat (`trm_captive`, default on,
  `trm_captiveurl` default `http://detectportal.firefox.com`); a detected
  portal keeps the uplink up so a login can happen.
- **`.login` scripts**: executable files in `/etc/travelmate/*.login`, one per
  uplink (`script`, `script_args`), exit code 0 = success → immediate
  connectivity re-check. Ships `wifibahn.login`, `telekom.login`,
  `vodafone.login`, `generic-user-pass.login`. README's recipe: record the
  portal flow in browser devtools (preserve log), replay with curl, fetch
  CSRF/session tokens at runtime, never hardcode credentials (pass via
  `script_args`).
- **VPN hook** (`trm_vpn`, default 0): travelmate (re)connects a
  `wireguard`/`openvpn` client after uplink changes. With an *externally*
  managed VPN (e.g. a systemd/procd unit of your own) it must stay 0, otherwise
  travelmate may tear the interface down (field report:
  [openwrt-mr3020-travel-router-fieldreport](openwrt-mr3020-travel-router-fieldreport.md)).
- Mail hook via msmtp; CLI (`travelmate.sh`) with `scan`, `setup`, `start`,
  `stop`, `status`, `process`, `restart`; status strings
  `connected`/`processing`/`not connected`.

## Key options (defaults)

`trm_iface` (set by wizard), `trm_captive=1`, `trm_netcheck=0`,
`trm_proactive=0`, `trm_autoadd=0`, `trm_randomize=0`, `trm_maxretry=3`,
`trm_minquality=35`, `trm_maxwait=30`, `trm_maxautoadd=5`, `trm_vpn=0`.

Note `trm_netcheck` is independent of `trm_captive`: with `trm_captive=0` a
portal is treated as a failed connectivity check and the uplink is disabled
after `trm_maxretry` attempts.

## Fit for a single-radio MT7628

Travelmate is the only candidate evaluated that explicitly supports
AP+STA on one radio and documents the throughput cost. It does **not** bond
uplinks (no MPTCP, no mwan3 integration): one active uplink at a time.
