# pricklepants offline

Status: ready-for-human
Type: task

## Symptom

`pricklepants` (10.0.0.1, lighthouse) has been unreachable since
**2026-11-23T00:06**, the timestamp of its last rsyslog write. `ping
10.0.0.1` is 100% loss and `ssh -p 42069` times out. The log watchdog alerted
on 2026-11-27 00:11 (`pricklepants: newest log 96h old (>48h)`).

This matters beyond one host: it is a Nebula lighthouse, and until P4 it was
an authorized `remotebuild` key holder on every builder.

## Evidence from the last day of logs

The host did not go quiet cleanly; earlyoom was thrashing:

- 1,266 × `notify_spawn_subprocess: fork error: Resource temporarily unavailable`
- 1,103 × `low memory! at or below SIGTERM limits: mem 8.00%, swap 5.00%`
- 684 × `kill failed: Timer expired`
- 619 × `kill_release: pid=... process_mrelease ... Invalid argument`
- 618 × `process ... did not exit`
- 278 × `sending SIGTERM to process ... ".lxmd-wrapped"` (repeated attempts on
  pid 1564132, VmRSS ~153MB, oom_score 762, and pid 1619842)
- 405 × `memory situation has recovered while selecting victim`
- 3 × `lxmf.service: Main process exited, code=exited, status=137/n/a`
- 5 × `borgbackup-job-pricklepants.service` failed or timed out
- 3 × `nixos-upgrade` killed with status=15/TERM

## Hypothesis

Memory exhaustion (earlyoom unable to reap `.lxmd-wrapped`, lxmf killed
repeatedly) either wedged the VPS or the provider suspended it. This is an
operator-side recovery, not a repo change.

## What is needed

Open the VPS console, check whether the instance is running, and if it is,
inspect memory (`systemctl status earlyoom`, `dmesg -T | tail`,
`journalctl -u lxmf -n 200`). If it keeps OOMing, the lxmf/earlyoom pair needs
a memory cap or an OOM-score fix before it is trusted again.

## Repo follow-up (done)

The stale `root@pricklepants` key was removed from
`modules/services/remote-builder.nix` so the dead host is no longer trusted by
every builder.
