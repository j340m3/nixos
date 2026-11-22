# Source: systemd — journald.conf and systemd-journal-upload

- URLs:
  - https://www.freedesktop.org/software/systemd/man/latest/journald.conf.html
  - https://www.freedesktop.org/software/systemd/man/latest/systemd-journal-upload.service.html
- Captured: 2026-11-04
- Type: official manual pages (systemd project)
- Versions: systemd 25x; defaults are compile-time and distro-dependent.

## Key extracts

- `Storage=` values: `volatile` keeps data only under `/run/log/journal`
  (memory, lost on reboot); `persistent` uses `/var/log/journal` with a
  fallback to `/run` during early boot/unwritable disk; `auto` chooses
  persistent iff `/var/log/journal` exists; `none` drops everything.
- The compiled default is `persistent` in the default namespace, but journald
  starts volatile until `systemd-journal-flush.service` runs `journalctl
  --flush` on boot.
- Changing to `volatile` does **not** delete existing persistent data.
- `SystemMaxUse=` defaults to 10% of the filesystem size, capped at 4 GiB
  (version-sensitive; check `journald.conf` on the host).
- Rate limiting defaults: `RateLimitIntervalSec=30s`, `RateLimitBurst=10000`
  messages per service — a burst above that is dropped and logged as
  "Suppressed N messages".
- `systemd-journal-upload` reads journal files (all accessible entries by
  default) and uploads them over **HTTP(S)**, default port **19532**, to a
  `systemd-journal-remote` endpoint. It sends raw journal fields, so the
  receiver keeps structured metadata rather than a syslog line.
- Upload is a separate service with its own cursor state; it is not a
  store-and-forward queue with disk buffering beyond the journal itself.

## Relevance

Senders run journald volatile today, so a reboot or crash loses the local
copy before it reaches woody. Persisting the journal with a small
`SystemMaxUse` on laptops is the simplest way to survive offline periods;
`systemd-journal-upload` is an alternative to rsyslog forwarding that
preserves structure but adds an HTTP receiver.

## Caveats

- `SystemMaxUse` interacts with `/var` size and disk wear on laptops; size it
  deliberately.
- journal-upload has no built-in long outage buffer; it replays from the
  journal cursor once the receiver returns.
