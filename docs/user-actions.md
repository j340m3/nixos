# User actions — runbook (2026-10-17, updated 2026-11-19)

Ordered checklist. Editing secrets needs the admin age key (not on the dev
machine). After any repo edit: `git add … && git commit && git push` — fleet
hosts build from GitHub (comin), on a host `sudo systemctl restart comin`
(check the exact unit: `systemctl list-units --no-pager | grep -i comin`)
re-triggers it if you're too impatient.

## 0. Nebula root rotation (new: automated by `just nebula-rotate`)

A full root-CA rotation tool now exists (`scripts/rotate-secrets.py
nebula-root`, docs in [secrets-101](secrets-101.md#rotate-the-root-ca-full-mesh-rotation)):
it generates the new root, re-signs every host cert, unifies the mesh IPs into
`modules/global/_constants.nix`, and fixes mrpotatohead's `10.0.0.5`-for-`10.0.0.6`
identity clash below automatically (dry-run by default — review, then `--yes`).

## 1. mrpotatohead: verify on-host nebula cert is 10.0.0.6 (roster already unified)

The `just nebula-rotate` pass moved the roster IPs into
`modules/global/_constants.nix` (mrpotatohead = 10.0.0.6). The remaining check
is on the host after its next rebuild:

```bash
ssh mrpotatohead  # (or however you reach it)
nebula-cert print -in /etc/nebula/self.crt   # must show 10.0.0.6
```

If it still prints `10.0.0.5`, re-sign with the helper (CA key on your side):
`python3 scripts/rotate-secrets.py nebula-cert --help`.

## 2. WireGuard on mrpotatohead (config already in repo, verify after rebuild)

```bash
ip a            # wg0 UP, 10.66.66.1/24 (same server key/pool as the other three)
iptables-save | grep ens6    # NAT masquerade goes out ens6
```

## 3. Reticulum identities

Each member host has a Reticulum identity in `secrets/hosts/<host>/reticulum.yaml`
(key `identity`, base64). The public transport hash and the Nix `rnsh`
destination hash live in `modules/global/_constants.nix` under `reticulum.identities`.

To rotate one host:

```bash
NIXPKGS_ALLOW_UNFREE=1 nix shell --impure nixpkgs#python3Packages.rns -c bash -c '
  rnid -g /tmp/identity
  rnid -i /tmp/identity -p
  rnid -i /tmp/identity -H "rnsh"
'
sudo sops secrets/hosts/<host>/reticulum.yaml   # set identity to base64 of /tmp/identity
```

Update `reticulum.identities.<host>.hash` and `.nix`, rebuild that host and the
public transports, then check with `rnstatus` and `rnprobe <nix-destination>`.

## 4. wifi rendered-env spot-check

Wi-Fi profiles are fed by a sops-rendered dotenv file, not by the raw secret
files. Check that it exists and is root-only without printing it:

```bash
ssh <host-with-wifi>  # woody/lenny/slinky
sudo test -s /run/secrets/rendered/nm-wifi.env
sudo stat -c '%a %U:%G' /run/secrets/rendered/nm-wifi.env   # expect 400 root:root
sudo grep -c '^PHONE_SSID=' /run/secrets/rendered/nm-wifi.env  # expect 1
```

Do not `cat` the file: it contains the SSIDs and PSKs in plaintext.

Before deploying a secret change, run `just check-wifi-secrets-live` on the
operator machine; it decrypts and validates lengths without printing values.

## 5. Mango rendezvous (ticket 11)

The travel router reaches the fleet three ways, in order of preference:
WireGuard (pricklepants, udp/55025), SSH/SOCKS on tcp/443 (pricklepants),
iodine DNS tunnel on udp+tcp/53 (jessie). Tang unlocks the vault over
https/443 on **mrpotatohead**, deliberately not the WG hub: a hub outage must
not also block vault unlock. Repo side is done; the steps below are the
operator half.

### DNS (at the registrar, before the first deploy)

- `A/AAAA tang.kauderwels.ch` -> mrpotatohead.
- `A ns1.kauderwels.ch` -> jessie. It must be an **A/AAAA record, never a
  CNAME**, and the delegation points at a name, never an IP.
- Delegate the **apex `y0u.pw`** (`NS ns1.kauderwels.ch`, at the registrar).
  Apex is the shortest possible topdomain; keep the zone empty. Rationale and
  the per-query overhead table: [wiki](wiki/concepts/iodine-domain-delegation.md).

### Deploy

Push, then let comin pick it up (`sudo systemctl restart comin` on each host)
or `just rebuild <host>`: jessie (iodine), mrpotatohead (Tang + ACME cert),
pricklepants (443 stream front). Nothing is enabled on a host until this step.

### Verify

```bash
dig +short NS y0u.pw @1.1.1.1            # -> ns1.kauderwels.ch
dig @ns1.kauderwels.ch -t NS y0u.pw      # delegation visible on jessie
curl -s https://tang.kauderwels.ch/adv | head -c 80   # 200 + JWS body
ssh -p 443 <wheel-user>@pricklepants                    # banner, no TLS
ssh -p 443 -D 1080 <wheel-user>@pricklepants            # SOCKS5 on :1080
curl --socks5-hostname 127.0.0.1:1080 https://ifconfig.me
```

`tang-show-keys 8443` **on mrpotatohead** prints the thp; pin that value in
the vault's clevis binding (ticket 14). Pinning the thp is what makes a
compromised DNS answer harmless.

### Rotate and revoke

| Secret | Rotate | Revoke a lost device |
|---|---|---|
| WireGuard peer | `just wg update mango --rotate-psk`, rebuild the WG hosts | `just wg delete mango`, rebuild the WG hosts |
| Tang keys | `sudo systemctl stop tang && sudo rm -rf /var/lib/tang && sudo systemctl start tang`, then re-pin the new thp | `sudo systemctl disable --now tang && sudo rm -rf /var/lib/tang` — Tang stays off and every old binding fails closed |
| iodine password | `just snano secrets/services/iodine/secrets.yaml`, rebuild jessie | same: rotate; there is no per-client identity |

The iodine password is read from stdin by `iodined` (never argv). Get it for a
manual client run with `just snano` or:
`SOPS_AGE_KEY="$(rbw get age-key-nixos | xargs)" sops -d secrets/services/iodine/secrets.yaml` —
do not paste the output into a transcript or a shell history.

## 6. Loose ends (say the word and I'll take one of them)

- **Note (not a task):** nixpkgs 26.11 removed Nextcloud's declarative
  `adminuser`/`adminpassFile`. An existing install keeps its admin in the DB;
  a fresh install needs `nextcloud-occ user:add <name>` + `nextcloud-occ
  group:adduser admin <name>` (password in sops `nextcloud-admin-pass`).
- Rotate the admin password (initial hash still in git history).
- Endpoints in `modules/global/_constants.nix` are leased (DHCP/DHCPv6) — re-check
  `ip a` on the VPSs if peering ever acts up; roster comment says so too.
