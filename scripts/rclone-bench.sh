#!/usr/bin/env bash
# rclone mount A/B benchmark — plan by default, act only with --run.
#
# Compares two mount flag profiles against the same remote, sequentially, with
# a private cache per profile. Never touches the live mount or the live cache.
#
#   ./rclone-bench.sh --config /run/secrets/filen/nextcloud.conf \
#                     --remote filen:services/nextcloud \
#                     --sample-path some/dir
#
# Read phases need --sample-path (a directory the operator names); the script
# never walks the remote on its own. Writes need --write and go to a SEPARATE
# mount of ${remote%/*}/rclone-bench, never inside the data directory.
#
# --big-file is relative to the mount root; if it is not found there it is
# retried under --sample-path (so "--sample-path data --big-file out.dat"
# picks up data/out.dat).
#
# Exit codes: 0 ok (or plan printed), 1 usage, 2 refused safety check, 3 bench failure.
set -euo pipefail
umask 022

# --- defaults --------------------------------------------------------------

CONFIG=/run/secrets/filen/nextcloud.conf
REMOTE=filen:services/nextcloud
SAMPLE_PATH=""
SAMPLE_DEPTH=1              # --max-depth for the read sampling
BIG_FILE=""                 # relative to the mount root, else under SAMPLE_PATH
DATA_REMOTE=""              # REMOTE, or SCRATCH_REMOTE when --seed
SEED=0                      # build+upload a reproducible corpus and read that
SEED_FORCE=0                # re-upload even if the corpus looks complete
SEED_CLEAN=0                # purge the corpus after a successful run
SEED_SMALL=300              # files in corpus/small
SEED_SMALL_BYTES=32768      # bytes per small file
SEED_BIG_BYTES=$((64 * 1024 * 1024)) # corpus/big.bin
SEED_BYTES=0
SEED_STAGE=""               # local staging dir, removed by the trap
SEED_LAYOUT="deep"          # deep = 4 nested dirs, so per-segment costs show
REPEAT=1                    # full passes over every profile; medians reported
DROP_CACHES=1               # drop the OS page cache between profiles
SAMPLE_DEPTH_SET=0          # was --sample-depth given explicitly?
RESULTS=""                  # TSV of every measurement, for the median table
WRITE_SEQ=0
PROFILES="old,new"
SMALL_FILES=20              # distinct files read in the latency phase
SMALL_WRITES=200            # files written in the write phase (with --write)
SMALL_WRITE_BYTES=20480     # 20 KiB each
MAX_BYTES=$((512 * 1024 * 1024))
CACHE_ROOT=/var/cache/rclone-bench
MNT_ROOT=/mnt/rclone-bench
RUN=0
WRITE=0
KEEP=0

usage() {
  sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'
  cat <<'EOF'

Options:
  --config PATH        rclone config (default /run/secrets/filen/nextcloud.conf)
  --remote REMOTE      data remote (default filen:services/nextcloud)
  --sample-path PATH   dir under REMOTE used for read phases (required
                       unless --run is omitted)
  --big-file PATH      file for the throughput phase, relative to the mount
                       root; falls back to under --sample-path
  --sample-depth N     depth of the read sampling under --sample-path
                       (default 1; raise it when the small files live in
                       nested dirs, e.g. nextcloud previews)
  --profiles A,B       profiles to compare (default old,new)
  --small-files N      files read per latency round (default 20)
  --seed               build+upload a reproducible corpus under
                       <scratch>/corpus and read THAT instead of real data
                       (reused on later runs; mutually exclusive with
                       --sample-path and --big-file)
  --seed-force         re-upload the corpus even if it looks complete
  --seed-clean         purge the corpus after a successful run
  --seed-small N       small files in the corpus (default 300)
  --seed-small-bytes N bytes per small file (default 32768)
  --seed-big-bytes N   size of corpus/big.bin (default 67108864)
  --seed-layout L      flat | deep (default deep: 4 nested dirs, so the
                       per-segment path cost is actually exercised)
  --repeat N           run every profile N times, alternating the order,
                       and report the per-phase median (default 1)
  --no-drop-caches     do not drop the OS page cache before each profile
                       (default: drop it, so "cold" is cold)
  --write              enable the write phase (separate scratch mount)
  --small-writes N     files written per write round (default 200)
  --max-bytes BYTES    refuse plans above this (default 536870912)
  --keep               keep scratch data after a successful run
  --run                actually execute (default: print the plan)
  -h, --help           this text
EOF
}

# --- argument parsing ------------------------------------------------------

while [ $# -gt 0 ]; do
  case "$1" in
    --config) CONFIG=${2:?}; shift 2 ;;
    --remote) REMOTE=${2:?}; shift 2 ;;
    --sample-path) SAMPLE_PATH=${2:?}; shift 2 ;;
    --sample-depth) SAMPLE_DEPTH=${2:?}; SAMPLE_DEPTH_SET=1; shift 2 ;;
    --big-file) BIG_FILE=${2:?}; shift 2 ;;
    --profiles) PROFILES=${2:?}; shift 2 ;;
    --small-files) SMALL_FILES=${2:?}; shift 2 ;;
    --small-writes) SMALL_WRITES=${2:?}; shift 2 ;;
    --max-bytes) MAX_BYTES=${2:?}; shift 2 ;;
    --seed) SEED=1; shift ;;
    --seed-force) SEED=1; SEED_FORCE=1; shift ;;
    --seed-clean) SEED_CLEAN=1; shift ;;
    --seed-small) SEED_SMALL=${2:?}; shift 2 ;;
    --seed-small-bytes) SEED_SMALL_BYTES=${2:?}; shift 2 ;;
    --seed-big-bytes) SEED_BIG_BYTES=${2:?}; shift 2 ;;
    --seed-layout) SEED_LAYOUT=${2:?}; shift 2 ;;
    --repeat) REPEAT=${2:?}; shift 2 ;;
    --no-drop-caches) DROP_CACHES=0; shift ;;
    --write) WRITE=1; shift ;;
    --keep) KEEP=1; shift ;;
    --run) RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage; exit 1 ;;
  esac
done

for n in SMALL_FILES SMALL_WRITES SMALL_WRITE_BYTES MAX_BYTES SAMPLE_DEPTH \
  SEED_SMALL SEED_SMALL_BYTES SEED_BIG_BYTES REPEAT; do
  case "${!n}" in
    ''|*[!0-9]*) echo "refusing: $n must be a non-negative integer" >&2; exit 1 ;;
  esac
done
case "$SAMPLE_DEPTH" in
  0) echo "refusing: SAMPLE_DEPTH must be >= 1" >&2; exit 1 ;;
esac
case "$REPEAT" in
  0) echo "refusing: REPEAT must be >= 1" >&2; exit 1 ;;
esac
case "$SEED_LAYOUT" in
  flat|deep) : ;;
  *) echo "refusing: --seed-layout must be flat or deep" >&2; exit 1 ;;
esac
if [ "$SEED" = 1 ]; then
  case "$SEED_SMALL:$SEED_SMALL_BYTES:$SEED_BIG_BYTES" in
    *:0:*|0:*|*:0) echo "refusing: seed sizes must be > 0" >&2; exit 1 ;;
  esac
fi

# --- flags per profile -----------------------------------------------------
# One token per line; read with mapfile. Common mount flags live in COMMON.

COMMON=(
  --vfs-cache-mode full
  --vfs-cache-max-age 24h
  --vfs-cache-max-size 8G
  --vfs-cache-min-free-space 2G
  --vfs-links
  --allow-other
  --dir-perms 0770
  --log-level WARNING
)

flags_for() {
  case "$1" in
    old)
      printf '%s\n' \
        --dir-cache-time 5m \
        --attr-timeout 1s \
        --transfers 1 \
        --vfs-write-back 1h \
        --vfs-read-chunk-size 32M \
        --vfs-read-chunk-size-limit 1G \
        --tpslimit 16 \
        --tpslimit-burst 32 \
        --buffer-size 16M
      ;;
    new)
      printf '%s\n' \
        --dir-cache-time 1h \
        --attr-timeout 30s \
        --transfers 8 \
        --vfs-write-back 30s \
        --buffer-size 8M \
        --filen-upload-concurrency 4
      ;;
    # same as "new" but with the read-ahead buffer the fleet ran before, to
    # separate the buffer_size change from the rest
    new16)
      printf '%s\n' \
        --dir-cache-time 1h \
        --attr-timeout 30s \
        --transfers 8 \
        --vfs-write-back 30s \
        --buffer-size 16M \
        --filen-upload-concurrency 4
      ;;
    *)
      echo "unknown profile: $1" >&2
      return 1
      ;;
  esac
}

IFS=, read -r -a PROFILE_LIST <<<"$PROFILES"
for p in "${PROFILE_LIST[@]}"; do
  flags_for "$p" >/dev/null || exit 1
done

# --- safety derivations ----------------------------------------------------

# scratch remote is a sibling of the data remote, and must be named rclone-bench
SCRATCH_REMOTE="${REMOTE%/*}/rclone-bench"
case "$SCRATCH_REMOTE" in
  */rclone-bench) : ;;
  *) echo "refusing: derived scratch remote '$SCRATCH_REMOTE' does not end in /rclone-bench" >&2; exit 2 ;;
esac

if [ "$RUN" = 1 ]; then
  [ "$(id -u)" = 0 ] || { echo "refusing: mount + sops secret read require root" >&2; exit 2; }
  [ -r "$CONFIG" ] || { echo "refusing: cannot read $CONFIG" >&2; exit 2; }
  [ -n "$SAMPLE_PATH" ] || [ "$SEED" = 1 ] \
    || { echo "refusing: --sample-path (or --seed) is required with --run" >&2; exit 2; }
fi

# both paths name objects INSIDE the remote; a local path here is a mistake
case "$BIG_FILE" in
  /*) echo "refusing: --big-file is relative to the mount root (inside the remote), not a local path; drop the leading slash: ${BIG_FILE#/}" >&2; exit 2 ;;
esac

# --seed builds and uploads its own corpus, so it owns both read inputs
if [ "$SEED" = 1 ]; then
  [ -z "$SAMPLE_PATH" ] || { echo "refusing: --seed supplies its own sample path; drop --sample-path" >&2; exit 2; }
  [ -z "$BIG_FILE" ] || { echo "refusing: --seed supplies its own big file; drop --big-file" >&2; exit 2; }
  DATA_REMOTE=$SCRATCH_REMOTE
  SAMPLE_PATH="corpus/$SEED_LAYOUT/small"
  BIG_FILE="corpus/$SEED_LAYOUT/big.bin"
  SEED_BYTES=$((SEED_SMALL * SEED_SMALL_BYTES + SEED_BIG_BYTES))
  # a deep corpus needs depth 4 dirs + the file; a shorter --sample-depth
  # would silently sample nothing
  case "$SEED_LAYOUT" in
    deep)
      if [ "$SAMPLE_DEPTH_SET" = 1 ] && [ "$SAMPLE_DEPTH" -lt 5 ]; then
        echo "refusing: --seed-layout deep needs --sample-depth >= 5" >&2; exit 2
      fi
      [ "$SAMPLE_DEPTH_SET" = 1 ] || SAMPLE_DEPTH=5
      ;;
    flat) [ "$SAMPLE_DEPTH_SET" = 1 ] || SAMPLE_DEPTH=1 ;;
  esac
else
  DATA_REMOTE=$REMOTE
  SEED_BYTES=0
fi

command -v umount >/dev/null 2>&1 \
  || { echo "refusing: umount not found (util-linux missing from PATH)" >&2; exit 2; }

# rough byte budget: writes + one big file; reads are counted separately
PLAN_BYTES=$((SMALL_WRITES * SMALL_WRITE_BYTES))
if [ -n "$BIG_FILE" ] && [ "$SEED" = 0 ]; then
  PLAN_BYTES=$((PLAN_BYTES + MAX_BYTES / 2)) # unknown size: budget half the cap
fi
PLAN_BYTES=$((PLAN_BYTES + SEED_BYTES))
if [ "$PLAN_BYTES" -gt "$MAX_BYTES" ]; then
  echo "refusing: planned writes+seed+bigfile ≈ $PLAN_BYTES bytes > --max-bytes $MAX_BYTES" >&2
  exit 2
fi

# --- plan ------------------------------------------------------------------

print_plan() {
  cat <<EOF
rclone mount A/B benchmark — PLAN (nothing executed)

  config          : $CONFIG
  data remote     : $DATA_REMOTE$([ "$SEED" = 1 ] && echo "   (--seed corpus)")
  scratch remote  : $SCRATCH_REMOTE   (with --write$( [ "$SEED" = 1 ] && echo " and --seed" ))
  sample path     : ${SAMPLE_PATH:-<none: read phases skipped>}  (depth $SAMPLE_DEPTH)
  big file        : ${BIG_FILE:-<none: throughput phase skipped>}
  seed corpus     : $([ "$SEED" = 1 ] && echo "$SEED_SMALL x $SEED_SMALL_BYTES B + $SEED_BIG_BYTES B at $SCRATCH_REMOTE/corpus/$SEED_LAYOUT ($SEED_LAYOUT)" || echo "disabled (--seed)")
  profiles        : $(IFS=,; echo "${PROFILE_LIST[*]}")
  passes          : $REPEAT (alternating profile order, median reported)
  page cache      : $([ "$DROP_CACHES" = 1 ] && echo "dropped before each profile" || echo "kept (--no-drop-caches)")
  mounts          : $MNT_ROOT/<profile>/{data,scratch}
  caches          : $CACHE_ROOT/<profile>   (removed before each profile)
  reads           : $SMALL_FILES files, each read 3x (cold, warm, warm)
  writes          : $([ "$WRITE" = 1 ] && echo "$SMALL_WRITES x $SMALL_WRITE_BYTES B" || echo "disabled (--write)")
  byte budget     : $PLAN_BYTES / $MAX_BYTES

Per profile, sequentially:
  1. rm -rf $CACHE_ROOT/<profile>; mkdir -p it; drop the page cache
  2. rclone mount $DATA_REMOTE $MNT_ROOT/<profile>/data  <profile flags>$([ "$SEED" = 1 ] && echo " --read-only")
  3. ls $SAMPLE_PATH through the mount, twice                (metadata cold/warm)
  4. with depth >= 2: ls the parent dir of each sampled file (per-segment cost)
  5. read \$SMALL_FILES sampled files through the mount, 3 rounds (latency)
  6. optional: read \$BIG_FILE through the mount              (throughput)
  7. unmount (fusermount3/fusermount/umount)              (flush + teardown)
  8. with --write: mount $SCRATCH_REMOTE, write N small files, time the
     local write and the unmount (which flushes the write-back cache),
     then rclone purge $SCRATCH_REMOTE                       (only that path)

Guards in effect:
  - never recurses the data remote; only --sample-path is listed, --max-depth 1
  - every rclone call runs under timeout
  - scratch writes only under $SCRATCH_REMOTE, asserted by name
  - \`rm -rf\` targets are asserted to live under $CACHE_ROOT
  - live mount and live cache (/var/cache/rclone) are never touched
EOF
}

# --- helpers ---------------------------------------------------------------

now_ms() { date +%s%3N; }

log() { printf '%s\n' "$*" >&2; }

die() { log "FAILED: $*"; exit 3; }

# every measurement goes through here: printed, and kept for the median table
emit() { # $1 profile, $2 phase, $3 ms, $4 note
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "${4:--}" | tee -a "$RESULTS"
}

# "cold" only means anything if the kernel is not holding the bytes already.
drop_caches() {
  [ "$DROP_CACHES" = 1 ] || return 0
  sync
  echo 3 >/proc/sys/vm/drop_caches 2>/dev/null \
    || log "note: cannot drop the page cache; 'cold' rounds may read from RAM"
}

# run a command under timeout, echo elapsed ms; fails the script on error.
# The wrapped command's stdout is discarded: this returns ONLY the number, so
# callers can safely capture it (`ms=$(timed ls -1 ...)`).
timed() {
  local start end
  start=$(now_ms)
  timeout 600 "$@" >/dev/null || die "command failed: $*"
  end=$(now_ms)
  echo $((end - start))
}

cache_guard() { # $1 = dir
  case "$1" in
    "$CACHE_ROOT"/*) : ;;
    *) die "refusing to rm -rf outside $CACHE_ROOT: $1" ;;
  esac
}

# fusermount is not guaranteed in root's PATH: NixOS ships it as a setuid
# wrapper (and rclone links fuse3, so the name is fusermount3). Resolve once,
# then fall back to plain umount, which is always present and is what forces
# the write-back flush for a root-owned mount.
FUSERMOUNT_BIN=""
for c in "${FUSERMOUNT:-}" fusermount3 fusermount \
  /run/wrappers/bin/fusermount3 /run/wrappers/bin/fusermount; do
  [ -n "$c" ] || continue
  if command -v "$c" >/dev/null 2>&1; then
    FUSERMOUNT_BIN=$c
    break
  fi
done

umount_mnt() { # $1 = mountpoint
  if [ -n "$FUSERMOUNT_BIN" ] && "$FUSERMOUNT_BIN" -u "$1" 2>/dev/null; then
    return 0
  fi
  umount "$1"
}

wait_mount() { # $1 = mountpoint, $2 = seconds
  local i
  for i in $(seq 1 "$2"); do
    mountpoint -q "$1" && return 0
    if [ -n "$MOUNT_PID" ] && ! kill -0 "$MOUNT_PID" 2>/dev/null; then
      return 1 # rclone exited (bad flag, auth failure, ...)
    fi
    sleep 1
  done
  return 1
}

# --- per-profile run -------------------------------------------------------

MOUNT_PID=""
cleanup_mounts() {
  if [ -n "$MOUNT_PID" ] && kill -0 "$MOUNT_PID" 2>/dev/null; then
    kill "$MOUNT_PID" 2>/dev/null || true
    wait "$MOUNT_PID" 2>/dev/null || true
  fi
  MOUNT_PID=""
  for d in "$MNT_ROOT"/*/*; do
    mountpoint -q "$d" 2>/dev/null && umount_mnt "$d" 2>/dev/null || true
  done
  [ -n "$SEED_STAGE" ] && rm -rf "$SEED_STAGE" || true
  [ -n "$RESULTS" ] && rm -f "$RESULTS" || true
}
trap cleanup_mounts EXIT INT TERM

start_mount() { # $1 profile, $2 remote, $3 mountpoint, $4 cache, $5 = "ro"
  local profile=$1 remote=$2 mnt=$3 cache=$4 ro=${5:-}
  local -a cmd flags
  mapfile -t flags < <(flags_for "$profile")
  mkdir -p "$mnt" "$cache"
  mountpoint -q "$mnt" && die "$mnt already mounted"
  cmd=(rclone mount "$remote" "$mnt"
    --config "$CONFIG"
    --cache-dir "$cache"
    "${COMMON[@]}")
  [ "$ro" = ro ] && cmd+=(--read-only)
  cmd+=("${flags[@]}")
  "${cmd[@]}" &
  MOUNT_PID=$!
  wait_mount "$mnt" 60 || die "mount did not come up: $mnt"
}

stop_mount() { # $1 = mountpoint
  umount_mnt "$1" || die "unmount failed: $1"
  if [ -n "$MOUNT_PID" ]; then
    wait "$MOUNT_PID" 2>/dev/null || true
    MOUNT_PID=""
  fi
}

sample_files() { # $1 = remote sample path, $2 = count -> lines relative to it
  # sed, not head: head would SIGPIPE rclone under pipefail
  timeout 120 rclone lsf --files-only --max-depth "$SAMPLE_DEPTH" \
    --config "$CONFIG" "$DATA_REMOTE/$1" 2>/dev/null | sed -n "1,${2}p"
}

run_profile() {
  local profile=$1
  local cache="$CACHE_ROOT/$profile"
  local data_mnt="$MNT_ROOT/$profile/data"
  local scratch_mnt="$MNT_ROOT/$profile/scratch"

  cache_guard "$cache"
  rm -rf "$cache"
  mkdir -p "$cache" "$data_mnt"
  drop_caches

  log "[$profile] mounting $DATA_REMOTE -> $data_mnt"
  if [ "$SEED" = 1 ]; then
    start_mount "$profile" "$DATA_REMOTE" "$data_mnt" "$cache" ro
  else
    start_mount "$profile" "$DATA_REMOTE" "$data_mnt" "$cache"
  fi

  # metadata, through the mount (this is what dir-cache-time/attr-timeout govern)
  [ -d "$data_mnt/$SAMPLE_PATH" ] \
    || die "sample path not visible through the mount: $SAMPLE_PATH"
  local ms
  ms=$(timed ls -1 "$data_mnt/$SAMPLE_PATH")
  emit "$profile" metadata-listing-cold "$ms" -
  ms=$(timed ls -1 "$data_mnt/$SAMPLE_PATH")
  emit "$profile" metadata-listing-warm "$ms" -

  # sample once, via rclone (not the mount) so the list is stable and untimed
  local -a files
  mapfile -t files < <(sample_files "$SAMPLE_PATH" "$SMALL_FILES")

  # nested layouts: listing the parent of each sampled file is the only phase
  # that pays the per-segment path cost the flat listing hides
  if [ "${#files[@]}" -gt 0 ] && [ "$SAMPLE_DEPTH" -ge 2 ]; then
    local -a dirs=()
    local rel dir seen=" "
    for rel in "${files[@]}"; do
      dir=$(dirname "$rel")
      case "$seen" in *" $dir "*) continue ;; esac
      seen="$seen$dir "
      dirs+=("$data_mnt/$SAMPLE_PATH/$dir")
    done
    for round in cold warm; do
      [ "$round" = cold ] && drop_caches
      ms=$(timed ls -1 "${dirs[@]}")
      emit "$profile" "metadata-deep-$round" "$ms" "${#dirs[@]} dirs"
    done
  fi

  if [ "${#files[@]}" -eq 0 ]; then
    log "[$profile] no files under $SAMPLE_PATH; skipping latency rounds"
  else
    local round f start end
    for round in cold warm warm2; do
      if [ "$round" = cold ]; then
        umount_mnt "$data_mnt" || die "unmount failed: $data_mnt"
        wait "$MOUNT_PID" 2>/dev/null || true; MOUNT_PID=""
        if [ "$SEED" = 1 ]; then
          start_mount "$profile" "$DATA_REMOTE" "$data_mnt" "$cache" ro
        else
          start_mount "$profile" "$DATA_REMOTE" "$data_mnt" "$cache"
        fi
      fi
      start=$(now_ms)
      for f in "${files[@]}"; do
        timeout 30 cat "$data_mnt/$SAMPLE_PATH/$f" >/dev/null \
          || die "read failed: $SAMPLE_PATH/$f"
      done
      end=$(now_ms)
      emit "$profile" "small-read-$round" $((end - start)) "${#files[@]} files"
    done
  fi

  if [ -n "$BIG_FILE" ]; then
    local big_rel="$BIG_FILE"
    if [ ! -e "$data_mnt/$big_rel" ] && [ -e "$data_mnt/$SAMPLE_PATH/$big_rel" ]; then
      big_rel="$SAMPLE_PATH/$big_rel"
      log "[$profile] note: --big-file resolved to $big_rel"
    fi
    [ -e "$data_mnt/$big_rel" ] \
      || die "big file not found: $BIG_FILE (tried the mount root and the sample path)"
    ms=$(timed cat "$data_mnt/$big_rel")
    emit "$profile" big-read "$ms" "$big_rel"
  fi

  stop_mount "$data_mnt"

  if [ "$WRITE" = 1 ]; then
    run_write_phase "$profile" "$scratch_mnt" "$cache"
  fi
}

run_write_phase() { # $1 profile, $2 mountpoint, $3 cache dir
  local profile=$1 mnt=$2 cache=$3
  local stamp wstart wend fstart fend
  WRITE_SEQ=$((WRITE_SEQ + 1))
  stamp="$(date +%Y%m%d-%H%M%S)-$$-$WRITE_SEQ"

  log "[$profile] mounting $SCRATCH_REMOTE -> $mnt"
  drop_caches
  timeout 120 rclone mkdir --config "$CONFIG" "$SCRATCH_REMOTE" || die "mkdir failed"
  start_mount "$profile" "$SCRATCH_REMOTE" "$mnt" "$cache"

  mkdir -p "$mnt/$stamp"
  wstart=$(now_ms)
  for i in $(seq 1 "$SMALL_WRITES"); do
    head -c "$SMALL_WRITE_BYTES" /dev/urandom >"$mnt/$stamp/f$i.bin" \
      || die "write failed at $i"
  done
  wend=$(now_ms)
  emit "$profile" small-write-local $((wend - wstart)) "$SMALL_WRITES files"

  # unmount flushes the write-back cache; this is the upload cost
  fstart=$(now_ms)
  stop_mount "$mnt"
  fend=$(now_ms)
  emit "$profile" small-write-flush $((fend - fstart)) "$SMALL_WRITES files"

  # Sanity check on the line above: at ~40 ms RTT, 200 uploads cannot complete
  # in the sub-second flush times we measured, so the unmount may be aborting
  # the writeback instead of awaiting it. Count what actually landed. Costs one
  # listing, runs after the measurement, and never fails the run.
  landed=$(timeout 60 rclone lsf --config "$CONFIG" --recursive --files-only \
    "$SCRATCH_REMOTE/$stamp" 2>/dev/null | wc -l)
  if [ "$landed" -ne "$SMALL_WRITES" ]; then
    log "warning: $landed/$SMALL_WRITES files reached the remote; small-write-flush did not measure the upload"
  fi

  if [ "$KEEP" = 1 ]; then
    log "[$profile] keeping $SCRATCH_REMOTE/$stamp (--keep)"
  else
    timeout 300 rclone purge --config "$CONFIG" "$SCRATCH_REMOTE/$stamp" \
      || log "warning: could not purge $SCRATCH_REMOTE/$stamp"
  fi
}

# --- seed corpus -----------------------------------------------------------
# One upload, then reused forever (unless --seed-force). Content is random so
# Filen cannot dedupe it into something cheaper than a real download, and each
# small file is a different slice so the server sees distinct chunks.

seed_corpus() {
  # layout is part of the path: a flat corpus is not a substitute for a deep
  # one, and the count/bytes check cannot tell them apart
  local corpus="$SCRATCH_REMOTE/corpus/$SEED_LAYOUT"
  local small_dir="$corpus/small" big_obj="$corpus/big.bin"
  local want_small=$((SEED_SMALL * SEED_SMALL_BYTES))
  local json count bytes bigbytes nblk i

  if [ "$SEED_FORCE" = 0 ]; then
    json=$(timeout 300 rclone size --json --config "$CONFIG" "$small_dir" 2>/dev/null || true)
    count=$(printf '%s' "$json" | sed -n 's/.*"count":\([0-9]*\).*/\1/p')
    bytes=$(printf '%s' "$json" | sed -n 's/.*"bytes":\([0-9]*\).*/\1/p')
    json=$(timeout 300 rclone size --json --config "$CONFIG" "$big_obj" 2>/dev/null || true)
    bigbytes=$(printf '%s' "$json" | sed -n 's/.*"bytes":\([0-9]*\).*/\1/p')
    if [ "${count:-0}" = "$SEED_SMALL" ] && [ "${bytes:-0}" = "$want_small" ] \
      && [ "${bigbytes:-0}" = "$SEED_BIG_BYTES" ]; then
      log "[seed] reusing existing corpus at $corpus ($SEED_SMALL x $SEED_SMALL_BYTES B + $SEED_BIG_BYTES B)"
      return 0
    fi
  fi

  # only our own corpus path, never anything else under the scratch remote.
  # lsf first: purge on a missing directory is noisy and we cannot tell it
  # apart from a real failure.
  if timeout 120 rclone lsf --max-depth 1 --config "$CONFIG" "$corpus" >/dev/null 2>&1; then
    log "[seed] replacing the existing corpus at $corpus"
    timeout 300 rclone purge --config "$CONFIG" "$corpus" \
      || die "cannot purge the existing corpus at $corpus"
  fi

  SEED_STAGE=$(mktemp -d "${TMPDIR:-/tmp}/rclone-bench-seed.XXXXXX")
  log "[seed] generating corpus in $SEED_STAGE"

  # one random block, sliced at different offsets: distinct chunks, no dedupe
  nblk=$((16777216 / SEED_SMALL_BYTES))
  [ "$nblk" -ge 1 ] || nblk=1
  head -c $((nblk * SEED_SMALL_BYTES)) /dev/urandom >"$SEED_STAGE/block.bin" \
    || die "cannot generate the random block"
  mkdir -p "$SEED_STAGE/small"
  i=1
  while [ "$i" -le "$SEED_SMALL" ]; do
    if [ "$SEED_LAYOUT" = deep ]; then
      # 4 levels, injective for i < 4*7*11*13, so every file gets its own
      # bucket path: resolving one costs 4 more dir-content requests
      sub="$((i % 4))/$((i % 7))/$((i % 11))/$((i % 13))"
      mkdir -p "$SEED_STAGE/small/$sub"
    else
      sub=""
    fi
    dd if="$SEED_STAGE/block.bin" of="$SEED_STAGE/small${sub:+/$sub}/f_$i.bin" \
      bs="$SEED_SMALL_BYTES" skip=$((i % nblk)) count=1 status=none \
      || die "cannot generate corpus file $i"
    i=$((i + 1))
  done
  head -c "$SEED_BIG_BYTES" /dev/urandom >"$SEED_STAGE/big.bin" \
    || die "cannot generate the big file"

  log "[seed] uploading (this is the only copy; later runs reuse it)"
  timeout 1800 rclone copy --config "$CONFIG" --transfers 4 --checkers 4 \
    "$SEED_STAGE/small" "$small_dir" || die "seed upload failed"
  timeout 1800 rclone copyto --config "$CONFIG" \
    "$SEED_STAGE/big.bin" "$big_obj" || die "seed big-file upload failed"

  rm -rf "$SEED_STAGE"
  SEED_STAGE=""
  log "[seed] corpus ready at $corpus"
}

# --- main ------------------------------------------------------------------

print_summary() {
  [ -s "$RESULTS" ] || return 0
  printf '\nmedian over %s pass(es):\n' "$REPEAT"
  printf 'profile\tphase\tms\tnote\n'
  # already sorted by (profile, phase, ms), so the middle row is the median
  sort -t$'\t' -k1,1 -k2,2 -k3,3n "$RESULTS" | awk -F'\t' '
    $1 == "profile" { next }
    { k = $1 SUBSEP $2; c[k]++; v[k, c[k]] = $3; p[k] = $1; ph[k] = $2 }
    END {
      for (k in c) {
        m = c[k]; mid = int((m + 1) / 2)
        printf "%s\t%s\t%s\t%d pass(es)\n", p[k], ph[k], v[k, mid], m
      }
    }' | sort -t$'\t' -k1,1 -k2,2
}

if [ "$RUN" = 0 ]; then
  print_plan
  exit 0
fi

RESULTS=$(mktemp "${TMPDIR:-/tmp}/rclone-bench-results.XXXXXX")
: >"$RESULTS"

[ "$SEED" = 1 ] && seed_corpus

timeout 120 rclone lsf --max-depth 1 \
  --config "$CONFIG" "$DATA_REMOTE/$SAMPLE_PATH" >/dev/null \
  || die "sample path not readable: $DATA_REMOTE/$SAMPLE_PATH"

log "cache dirs under $CACHE_ROOT; live cache untouched"
df -h "$CACHE_ROOT" 2>/dev/null || true

printf 'profile\tphase\tms\tnote\n'
for r in $(seq 1 "$REPEAT"); do
  # alternate the order every pass: whichever profile runs second inherits a
  # warm server-side cache and warm TCP/HTTP2 connections
  order=()
  if [ $((r % 2)) -eq 1 ]; then
    order=("${PROFILE_LIST[@]}")
  else
    for ((i = ${#PROFILE_LIST[@]} - 1; i >= 0; i--)); do
      order+=("${PROFILE_LIST[i]}")
    done
  fi
  log "pass $r/$REPEAT: ${order[*]}"
  for p in "${order[@]}"; do
    run_profile "$p"
  done
done

print_summary

if [ "$SEED" = 1 ] && [ "$SEED_CLEAN" = 1 ]; then
  timeout 300 rclone purge --config "$CONFIG" "$SCRATCH_REMOTE/corpus" \
    || log "warning: could not purge $SCRATCH_REMOTE/corpus"
  log "[seed] corpus removed (--seed-clean)"
fi

log "done"
