let
  # Single mesh roster: host.<name>.ip = nebula address, endpoints = public
  # udp endpoints (lighthouses only), lighthouses = the relay/DNS backbone.
  # Certs remain the actual identity; every roster host has an ip.
  # monitor = peerpatrol ping membership (false for laptops/new members).
  # Owns the mesh IPs formerly spread over secrets/shared.yaml
  # (hosts.<name>.ip/nebula): maintained by scripts/rotate-secrets.py
  # nebula-root.
  host = {
    pricklepants = {
      ip = "10.0.0.1";
      endpoints = [
        "194.164.125.154:4242"
        "[2a00:da00:f43a:8800::1]:4242"
      ];
      monitor = true;
    };
    buzz = {
      ip = "10.0.0.5";
      endpoints = [
        "194.164.54.40:4242"
        "[2a01:239:27f:fd00::1]:4242"
      ];
      monitor = true;
    };
    woody = {
      ip = "10.0.0.3";
      monitor = true;
    };
    mrpotatohead = {
      ip = "10.0.0.6";
      endpoints = [
        "85.214.10.114:4242"
        "[2a01:239:4ac:7300::1]:4242"
      ];
      monitor = true;
    };
    jessie = {
      ip = "10.0.0.7";
      endpoints = [
        "217.154.211.186:4242"
        "[2a01:239:396:fd00::1]:4242"
      ];
      monitor = true;
    };
    lenny = {
      ip = "10.0.0.4";
      monitor = true;
    };
    rex = {
      ip = "10.0.0.2";
      monitor = true;
    };
    slinky = {
      ip = "10.0.0.8";
      monitor = true;
    };
    bully = {
      ip = "10.0.0.11";
      monitor = false;
    };
    zurg = {
      ip = "10.0.0.10";
      # Intentionally offline; see log-watchdog's expectedOff too.
      monitor = false;
    };
  };

  # The DNS/relay backbone (names into the roster above). Endpoints are
  # leased public addresses (DHCP/DHCPv6, ~20min renewals, stable in
  # practice) — re-enter the roster from `ip a` when a provider rotates one.
  lighthouses = [
    "pricklepants"
    "buzz"
    "jessie"
    "mrpotatohead"
  ];

  sshPort = 42069;

  # Remote-build targets over the mesh (subset of `host`). A builder entry
  # enrolls a host as a build target; the accept side (remotebuild user,
  # trusted-users, authorizedKeys) is automatic for every mesh member
  # (modules/nebula.nix => modules/remote-builder.nix). Enrolling a host = its
  # ssh.pub in secrets/common/ssh/<h>/ (feeds knownHosts) and its root key in
  # modules/remote-builder.nix authorizedKeys. Opportunistic accelerators
  # only; absence means not attempted, unreachable falls back to local
  # builds.
  builders = [
    "mrpotatohead"
    "jessie"
    "woody"
  ];

  # TCP services reachable through the mesh: one check per distinct service
  # surface, not per sibling port of the same backend (an nginx front end's
  # 80/8080 are dropped; 443 stands in). A port listed here must already be
  # admitted by both gatekeeping layers for the mesh cidr (the service's
  # nebula.inbound rule and its nebula.mesh interface firewall opening).
  # Consumers: peerpatrol tcp checks only.
  meshServices = [
    {
      host = "woody";
      service = "immich";
      port = 2283;
    }
    {
      host = "woody";
      service = "paperless";
      port = 28981;
    }
    {
      host = "woody";
      service = "grafana";
      port = 2342;
    } # non-default http_port
    {
      host = "woody";
      service = "harmonia";
      port = 5000;
    }
    {
      host = "woody";
      service = "rsyslog";
      port = 514;
    }
    {
      host = "jessie";
      service = "radicle-node";
      port = 8776;
    }
    {
      host = "jessie";
      service = "radicle-web";
      port = 443;
    }
  ];

  # Reticulum fleet overlay. Public transports are the VPS lighthouses plus
  # jessie; every other roster host is a client. External peers are the
  # public testnet (no shared secret).
  reticulum = {
    port = 4242;
    publicHosts = lighthouses;
    vpsHosts = [
      "jessie"
      "mrpotatohead"
    ];
    externalPeers = [
      {
        name = "dismail";
        host = "rns.dismail.de";
        port = 7822;
      }
      {
        name = "fn";
        host = "202.61.243.41";
        port = 4965;
      }
      {
        name = "istanbul";
        host = "istanbul.reserve.network";
        port = 9034;
      }
      {
        name = "sydney";
        host = "sydney.reticulum.au";
        port = 4242;
      }
      {
        name = "sideband";
        host = "sideband.connect.reticulum.network";
        port = 7822;
      }
    ];
    # `hash` is the rnid identity hash (rnsh allowlist); `nix` is the base
    # rnsh destination hash used by the ssh shim (rnsh ignores -s here).
    identities = {
      pricklepants.hash = "dcdc9aeca3f90daa00f45654e2e38443";
      pricklepants.nix = "0efcb07069aec9c89763c549fa3ed0db";
      buzz.hash = "c2dea2b92488fe8284df38d9348d5770";
      buzz.nix = "5adf7ddc1a927af62cbfd22d1d8a393f";
      woody.hash = "f921a6b4ccb4477fbf27124bc724c30f";
      woody.nix = "252990ad10a5c148041aeac99fa2b54f";
      # Destination of woody's SEPARATE rnsh-borg listener (its own identity in
      # secrets/hosts/woody/reticulum.yaml borg_identity): the ssh shim maps
      # `woody-borg-rns` to this hash so borg jobs dial the backup bridge, not
      # the root nix daemon (ADR: borg over reticulum).
      woody.borg = "067d1f1ca78f19cd1c42ff9e3f19e1a9";
      mrpotatohead.hash = "cbda20fffed88a8a403766c4eec84c2f";
      mrpotatohead.nix = "9cd41760be653f33273ebf976840ab96";
      jessie.hash = "43456921b522914308923c8b0791ed56";
      jessie.nix = "378e66d79ec052cfec8e857d8a538b26";
      lenny.hash = "5f1c4a9f0bee5248a2f8e3c6d905f8a9";
      lenny.nix = "a2cf800d80b8ec01b4331483e31f650e";
      rex.hash = "3bcd6766e5cf13df42cc49cece312dd3";
      rex.nix = "b8e3998d8822ea9d5739a7099e26d9c4";
      slinky.hash = "d4a8944c1e5dccf5166c2884142667bf";
      slinky.nix = "ec395a7d5d6b299b71889743602ad607";
    };
  };
in
{
  nebula.cidr = "10.0.0.0/24";

  # Host storage tiers (improvement session 2026-11-12), consumed by the
  # factory-wired storage-opts carrier (modules/nix/storage.nix). Sizes at
  # decision time: buzz ~10G VPS, pricklepants ~10G VPS, jessie 60G,
  # rex 50G, slinky 128G, woody 200G. The bootstrap hosts are throwaway;
  # sid is WSL on a Windows-side disk (tierless = no app-kit decision).
  # small = CLI-only kit, medium = + messaging, large = full desktop kit.
  storageTier = {
    buzz = "small";
    pricklepants = "small";
    bootstrap = "small";
    bootstrap-impermanent = "small";
    jessie = "medium";
    mrpotatohead = "medium";
    rex = "medium";
    slinky = "medium";
    woody = "large";
    lenny = "large";
    zurg = "large";
    sid = "tierless";
  };
  # The mesh udp listen/peer port (suffix of every endpoint above).
  nebula.port = 4242;

  inherit
    host
    lighthouses
    meshServices
    reticulum
    sshPort
    ;

  # staticHostMap for nebula configs: all lighthouses except the host itself
  # (name -> ip + endpoints). Used by modules/services/nebula.nix:
  # constants.nebula.staticMap config.networking.hostName.
  nebula.staticMap =
    self:
    builtins.listToAttrs (
      map (h: {
        name = host.${h}.ip;
        value = host.${h}.endpoints;
      }) (builtins.filter (h: h != self) lighthouses)
    );

  buildHosts = builtins.listToAttrs (
    map (name: {
      inherit name;
      value = {
        connect = host.${name}.ip;
        port = sshPort;
        user = "remotebuild";
        # ADR 0018: kernel jobs demand requiredSystemFeatures "big-parallel"
        # (nixpkgs kernel build), so a builder without the feature never
        # receives one and the job stays local — the exact situation that kept
        # slinky's kernel on the RPi. Declare it on the machines that can
        # afford it and advertise their binfmt aarch64 (remote-builder.nix
        # arms emulation on every x86_64 mesh member), but never on the
        # 1-2 GB VPSes: a kernel build there is the bug, not the fix.
        # Opportunistic per ADR 0000: unreachable builders fall back to local.
        systems = [
          "x86_64-linux"
        ]
        ++ (if name == "pricklepants" || name == "jessie" then [ ] else [ "aarch64-linux" ]);
        supportedFeatures = if name == "pricklepants" || name == "jessie" then [ ] else [ "big-parallel" ];
      };
    }) builders
  );
}
