# Source: services.grafana module (nixpkgs master)

`status: current (researched 2026-10-17)`

- Module: `nixos/modules/services/monitoring/grafana.nix` — https://raw.githubusercontent.com/NixOS/nixpkgs/master/nixos/modules/services/monitoring/grafana.nix
- Consumer: `concepts/observability-stack.md`

## Options (concrete names)

- `services.grafana.enable`, `package` (mkPackageOption), `dataDir` (`/var/lib/grafana`), `openFirewall` (false), `declarativePlugins` (listOf path — link-farm; disables background plugin installer).
- `settings`: **freeform INI attrset** (pkgs.formats.ini, lists joined by spaces) rendered to `/etc/grafana/config.ini`. Typed sub-options mirror grafana `defaults.ini`:
  - `settings.server`: `http_addr` (NixOS default **127.0.0.1**, stricter than upstream), `http_port` (3000), `protocol`, `domain`, `root_url`, `enforce_domain`, `serve_from_sub_path`, cert/socket options.
  - `settings.security`: `admin_user`/`admin_password` (default admin/admin), `secret_key` (null; used to encrypt datasource secrets), `disable_initial_admin_creation`, cookie/HSTS/CSP knobs.
  - `settings.database` (type enum mysql/sqlite3/postgres, default sqlite3), `settings.smtp`, `settings.{users,analytics,plugins}` (e.g. `users.allow_sign_up=false`).
- Legacy flat options (`addr`, `port`, `domain`, `database.*`, `security.*`, `smtp.*`, `auth.*`, `extraOptions`) are **renamed/removed** modules mapping onto `settings.*` — old syntax still evaluates through `mkRenamedOptionModule` (e.g. `services.grafana.addr` → `settings.server.http_addr`); `extraOptions` and the `*File` variants were removed (file-provider substitution instead).
- Provisioning: `services.grafana.provision.datasources` (schema: `name`, `type`, `access`, `uid`, `url`, `editable`, `jsonData`, `secureJsonData` — rendered locally, `secureJsonData` lands in the world-readable store unless a file-provider path is used) → `apiVersion: 1, datasources: [...]` YAML.
- `services.grafana.provision.dashboards`: provider list → `providers: [...]` with `type=file`, `options.path` (a dir or single file is ln'd into a generated provisioning dir baked into `settings.paths.provisioning`).
- `services.grafana.provision.alerting`: `rules`, `contactPoints`, `policies`, `templates`, `muteTimings` (each `path` XOR `settings`). `provision.notifiers` removed (Grafana 11).
- Dashboard/exporter pairing: fanout dashboards for fritz-exporter ship as grafana.com IDs 13983/17751 (`sources/pdreker-fritz-exporter.md`).
