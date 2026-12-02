---
title: Aikar's flags — PaperMC docs + aikar.co original + small-heap criticism
url: https://docs.papermc.io/paper/aikars-flags/ ; https://aikar.co/2018/07/02/tuning-the-jvm-g1gc-garbage-collector-flags-for-minecraft/
kind: primary
accessed: 2026-10-17
---

# Aikar's flags digest

The canonical G1GC preset (unchanged set since Apr 2020 for MC ≥1.8):

```
-Xms=Xmx -XX:+UseG1GC -XX:+ParallelRefProcEnabled -XX:MaxGCPauseMillis=200
-XX:+UnlockExperimentalVMOptions -XX:+DisableExplicitGC -XX:+AlwaysPreTouch
-XX:G1NewSizePercent=30 -XX:G1MaxNewSizePercent=40 -XX:G1HeapRegionSize=8M
-XX:G1ReservePercent=20 -XX:G1HeapWastePercent=5 -XX:G1MixedGCCountTarget=4
-XX:InitiatingHeapOccupancyPercent=15 -XX:G1MixedGCLiveThresholdPercent=90
-XX:G1RSetUpdatingPauseTimePercent=5 -XX:SurvivorRatio=32
-XX:+PerfDisableSharedMem -XX:MaxTenuringThreshold=1
```

(plus informational `-Dusing.aikars.flags=... -Daikars.new.flags=true` markers;
repo omits them — fine.)

## Flag intent (per aikar.co / PaperMC docs)

- `Xms == Xmx`: G1 prefers a fixed heap; unused memory is wasted memory.
- `G1NewSize/MaxNewSizePercent 30/40`: MC allocates ~800MB/s+ of short-lived
  objects; a big young gen stops constant young collections + premature
  promotion.
- `G1HeapRegionSize=8M`: with the auto-sized (smaller) regions, 4MB+ allocations
  become "humongous" and promote straight to old gen.
- `MaxTenuringThreshold=1` + `SurvivorRatio=32`: let objects die young.
- `AlwaysPreTouch`: pre-touches all heap pages at start (mandatory for THP;
  on a 1G heap it also means the JVM is immediately resident — pairs with the
  fixed-heap design, but commits the RAM up front).
- `PerfDisableSharedMem`: GC stats off shared memory cause latency spikes under
  disk IO (evanjones.ca/jvm-mmap-pause).

## Recommended memory — sources disagree at the small end

- PaperMC docs: "at least **6-10GB**, no matter how few players... G1GC
  operates better with more memory"; leave ~1000-1500MB for OS overhead.
- aikar.co: "These flags work and scale accordingly to **any size of memory,
  even 500MB** but 1.15 will not do well with such low memory"; base set is
  tuned for ≥12G (only >12G heaps get the 40/50 + 16M region variant).
- Pufferfish hosting guide: "don't recommend allocating less than **2GB**".
- Community tuning guides (hostingbuff 2026, Obydux): "**Under 6 GB heap,
  Aikar's flags offer diminishing returns because G1GC's overhead isn't worth
  it** — for a 2-4 GB server just run plain `-Xms2G -Xmx2G`"; sub-2GB systems
  often see better efficiency from G1's lower overhead vs ZGC; don't mix
  Aikar's G1 preset with ZGC.

> CONTRADICTION: PaperMC recommends ≥6GB and says G1 "operates better with more
> memory"; aikar.co simultaneously claims the same flag set "scales... even
> 500MB". Community guides resolve it: below ~6GB the flags' overhead
> outweighs benefit, below 2GB a plain fixed heap is preferred. The repo runs
> the full Aikar set at a 1024M heap on jessie (`modules/minecraft-java.nix:26`)
> — cargo-culting risk acknowledged there as "tuned for a small heap"; if GC
> pauses or memory pressure bite, plain `-Xms1024M -Xmx1024M` (maybe +
> `MaxTenuringThreshold=1`, region size) is the documented fallback.

## 1GB-heaps generally

Hosting guides: 1GB works "barely" for vanilla with few players if
view-distance is reduced (~6) and plugins are few — exactly what jessie does
(`view-distance = 6`, `simulation-distance = 4`, `max-players = 5`).
