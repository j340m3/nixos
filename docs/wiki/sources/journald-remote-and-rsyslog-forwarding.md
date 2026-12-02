# Source: central logging options — journald remote vs rsyslog forwarding

`status: current (researched 2026-10-17)`

- Module: `nixos/modules/system/boot/systemd/journald-remote.nix` — https://raw.githubusercontent.com/NixOS/nixpkgs/blob/b3da656039dc7a6240f27b2ef8cc6a3ef3bccae7/nixos/modules/system/boot/systemd/journald-remote.nix
- rsyslog omfwd/imjournal: https://www.rsyslog.com/doc/configuration/modules/omfwd.html (TCP forwarding, disk-assisted queues)
- Consumer: `concepts/observability-stack.md`

## journald knobs in NixOS (options that exist today)

- `services.journald.settings.Journal.<x>` — freeform systemd `{ config, lib, pkgs format for journald.conf (e.g. `Storage` = volatile/persistent/auto/none, `MaxRetentionSec`, `RuntimeMaxUse`, `SystemMaxUse`, `ForwardToSyslog`) — repo sets these on both sides (`modules/logging.nix`, `modules/loghost.nix`).
- `services.journald.remote.*` — `systemd-journal-remote` **receiver** module exists upstream: `enable`, `listen` (https/http), `port` (19532), `output` (`/var/log/journal/remote/`, one `.journal` per source host, SplitMode=host), TLS via `settings.Remote.{ServerKeyFile,ServerCertificateFile,TrustedCertificateFile}`.
- `services.journald.upload.*` (default false) — the matching push side (clients stream their journal to a remote receiver).
- Known caveats from discourse threads: TLS setup friction is the main complaint; SystemMaxUse did not apply to `/var/log/journal/remote` until systemd PR #25076 (Dec 2023) — vacuum with `journalctl -m --vacuum-size=` if needed.

## rsyslog forwarding path (what this repo actually uses)

- Client (`modules/logging.nix`): `services.rsyslogd.enable` + `defaultConfig` loads **imjournal** (kernel journald reader with `StateFile="imjournal.state"`, `Ratelimit.Interval="300"`, `Ratelimit.Burst="30000"`), `imklog`, `mmjsonparse`; writes local files (/var/log/{auth.log,syslog,cron.log,...}); `extraConfig` forwards **everything** via `action(type="omfwd" target=woody.ip port="514" protocol="tcp" action.resumeRetryCount="-1" queue.type="linkedList" queue.size="10000" queue.filename="qfwd" queue.maxDiskSpace="32m" queue.saveOnShutdown="on")` — bounded 32MB disk queue, survive-shutdown persistence, infinite retry.
- Server (`modules/loghost.nix`): rsyslog `imtcp`+`imudp` inputs on 514 (TCP+UDP both allowed on the nebula interface; comment says UDP is legacy), templates into `/persist/rsyslog/%HOSTNAME%/%PROGRAMNAME%.log` (+ `messages.log`), logrotate weekly/rotate 8/compress with `olddir=/mnt/nas/rsyslog` (rclone SFTP mount offloading to the Synology).
- Duplicate-suppression knob: `ForwardToSyslog = false` on **both** sides — the hosted comment explains that with journald's upstream default `yes`, both `imjournal` and the syslog socket would deliver the same entry (clients: journald→rsyslog duplicates; loghost: its own messages re-entering its store via imuxsock).
