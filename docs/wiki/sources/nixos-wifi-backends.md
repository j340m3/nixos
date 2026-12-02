# Wi-Fi backends on NixOS: NetworkManager vs wpa_supplicant vs iwd

Status: current (researched 2026-10-17)

Sources: https://wiki.nixos.org/wiki/NetworkManager,
https://wiki.nixos.org/wiki/Iwd, NixOS discourse threads
"Declarative WiFi management" (2025-09) and "Enabling wireless networking
fails" (2025-01) + "Complaining about NetworkManager" (2026-04 blog with a
dissenting view).

## Backend guidance (upstream consensus)

- `networking.wireless` **is** wpa_supplicant. It conflicts with
  NetworkManager over interfaces ("Most users just want NM" — discourse
  2025-01, Prince213: not both for the same interface; an assertion
  also forbids NM + `networking.wireless.enable` both being on without
  unmanaged declarations).
- Desktops/laptops: **NetworkManager** — interactive/roaming, DE applet
  integration (GNOME/KDE applets do not support iwd or raw
  wpa_supplicant). Users need the `networkmanager` group.
- Headless with fixed networks: `networking.wireless` (wpa_supplicant)
  makes more sense (discourse 2025-09, debtquity/TLATER).
- **iwd**: `networking.wireless.iwd.enable` (mutually exclusive with
  `networking.wireless.enable`); can be NM's backend via
  `networking.networkmanager.wifi.backend = "iwd"` (else one daemon
  fights the other — was the root cause of a Jan-2026 unstable
  regression thread). Warning: iwd silently loses MAC randomization when
  driven by NM; experimental, no full wpa_supplicant parity. Dissent
  exists (2026-04 blog prefers iwd+networkd) but the wiki/applet
  ecosystem still favours NM for desktop.

## Secrets patterns

- wpa_supplicant: `networking.wireless.secretsFile` (`ext:`/env
  substitution), or `environmentFiles` with NM.
- NetworkManager `ensureProfiles.profiles` are rendered keyfiles; embed
  `$VAR` placeholders and feed them from
  `ensureProfiles.environmentFiles`; NixOS renders profiles into
  `/run/NetworkManager/system-connections/`. Profiles there are
  read-only and are re-ensured on boot; imperative nets created via
  nmcli/nmtui coexist without clobbering them.

## In-repo use

- `modules/wifi.nix` implements the envFiles pattern exactly:
  4 sops secrets (`wifi/{phone,home}/{ssid,psk}`) as NM environmentFiles,
  two profiles ("phone", "home") with `$PHONE_SSID`-style placeholders,
  `key-mgmt = "wpa-psk"`, autoconnect, stable-privacy IPv6
  (modules/wifi.nix:8-80).
- Imported by **slinky** (slinky/default.nix:29), **lenny**
  (lenny/default.nix:28), **woody** (woody/default.nix:38). sid/rex have
  no wifi module (WSL/VM). zurg does not import it (its own `./wifi.nix`
  remains commented out, zurg/default.nix:17) and runs GNOME+NM without
  declarative wifi profiles.
- All consumers set `networking.networkmanager.enable = true`
  themselves and put their user in `networkmanager` (e.g.
  slinky/local.nix:46-51, zurg/default.nix:112-118) — matching the
  upstream requirement for the NM group.
