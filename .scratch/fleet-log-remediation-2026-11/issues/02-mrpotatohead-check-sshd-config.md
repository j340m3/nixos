# mrpotatohead: hourly nixos-upgrade fails on check-sshd-config

Status: needs-info
Type: research

## Symptom

`nixos-upgrade.service` on `mrpotatohead` fails every hour (18 runs on
2026-11-27, 3 on 11-26, and further back). Every run ends in
`Failed to start NixOS Upgrade` → `Main process exited, code=exited,
status=1/FAILURE` → `Triggering OnFailure=` (telegram).

The failing derivation is always the same:

```
/nix/store/61dax52wzmy8g1i96fbaf0bx07xzm2i0-check-sshd-config.drv
```

whose builder is `sshd -G -T -C lport=42069 -f .../sshd.conf-final > /dev/null;
touch $out`, with `openssh-rns-shim` in `nativeBuildInputs` (the shim replaces
`ssh`; `sshd` there is a plain symlink to openssh 10.6p1).

## Evidence

- The exact command runs locally on woody in **17 ms**, exit 0, and
  `nix-store -r` of that drv on woody produces
  `/nix/store/xjzpragz258xd423n3p2jldph3y8dahd-check-sshd-config`. The sshd
  config is valid.
- The drv is scheduled on `ssh-ng://jessie-rns` first (~110 s), then on
  `ssh-ng://mrpotatohead-rns` (~7-30 s).
- At the same second, both builder-side daemons log
  `unexpected Nix daemon error: error: interrupted by the user` (e.g. jessie
  pid 2035021 at 16:05:16, potato pid 492949 at 16:05:17). Potato's client
  then logs `error: Nix daemon disconnected unexpectedly (maybe it crashed?)`.
- The daemons themselves stay alive and keep building other derivations in the
  same run (children reaped at 16:06:09 and 16:08:45). No OOM/earlyoom lines
  in potato's messages.log.
- The output path keeps being garbage-collected in between runs, so an
  "already built" shortcut never saves the run.
- Some runs fail on a different drv (`initrd-linux-6.18.64`,
  `unit-script-nextcloud-update-db-start`), always with the same disconnect
  pattern.

## Reading

The abort is initiated on the **client** side (potato's nix-daemon), and it
hits two independent builders at once. It is not an sshd config error and not
a builder memory problem. Something in potato's client/coordination path
interrupts the build when this specific derivation is involved.

## Blocker

No root SSH to mrpotatohead or jessie from the analysis shell
(`/run/reticulum/identity` is not readable as `jeromeb`), so live tracing is
impossible. Needed: root on potato, then watch
`journalctl -u nix-daemon -f` during a manual `systemctl start nixos-upgrade`
and capture `ss -tnp` / `strace -f -p <daemon-child>`.

## Ownership note

The `openssh-rns-shim` layer is being reworked by another agent. Do not change
shim or builder wiring as part of this ticket; coordinate instead.

## Not the fix

Dropping potato from `builders` or pinning the derivation to build locally
would hide a real coordination bug while leaving the next trivial drv to trip
over it.
