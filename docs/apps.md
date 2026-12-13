# App catalog

Everything Flux deploys from `apps/`, one row per folder. `make lint` fails if an
`apps/<name>/` folder has no row here, so this list can't drift from the repo.
New app: `make new-app` (see [adding an app](#adding-an-app)).

URLs are `https://<host>.tail2d1c89.ts.net` (tailnet only). "Node" is where the app
is pinned; blank means it can run on either node.

| App | What it does | URL host | Node | Image(s) | Data / backup |
|---|---|---|---|---|---|
| [homepage](../apps/homepage/) | Landing page with links and widgets for everything | `home` | | `ghcr.io/gethomepage/homepage` | config only (ConfigMap) |
| [headlamp](../apps/headlamp/) | Web UI for the cluster: logs, restarts, editing | `cluster` | | `ghcr.io/headlamp-k8s/headlamp` | none (token in Secret) |
| [filebrowser](../apps/filebrowser/) | FileBrowser Quantum: web file manager for the media library | `files` | server1 | `gtstef/filebrowser` | PVC `filebrowser-data`, backed up |
| [csfloat-watch](../apps/csfloat-watch/) | CSFloat search URLs → Discord alerts, plus a Discord bot | `csfloat-watch` | | `ghcr.io/landonreese/csfloat-watch` (CI, bumped by hand) | PVC `csfloat-watch-data`, backed up |
| [gatus](../apps/gatus/) | Uptime checks and backup heartbeats → Discord | `status` | server2 | `twinproduction/gatus` | PVC `gatus-data`, backed up |
| [beszel](../apps/beszel/) | Host metrics (CPU, RAM, disk, temps) and alerts; agent on every node | `beszel` | hub: server2 | `henrygd/beszel`, `henrygd/beszel-agent` | PVC `beszel-data`, backed up |
| [glitchtip](../apps/glitchtip/) | Error tracking (Sentry-compatible), server-side errors only | `glitchtip` | server2 | `glitchtip/glitchtip`, `postgres` | PVCs, **not** backed up (30-day retention) |
| [backup](../apps/backup/) | Nightly restic backups, each server to the other | – | both | `restic/restic`, `restic/rest-server`, `postgres` | the backups themselves; see [architecture](architecture.md#backups-appsbackup-since-2026-12-03) |
| [davecs](../apps/davecs/) | The 0.007 Collection: Dave's Steam inventory (with floats), synced every 6 h onto a weapon wall behind the frosted glass wall of an underground spy bunker. Levels (red/maroon 0.007 showcase, then Other / Misc): ConfigMap `davecs-levels`. Code: `LandonReese/davecs` | davecs.com (public); `museum` | | `ghcr.io/landonreese/davecs` (CI, private, bumped by hand) | PVC `davecs-data` (SQLite + images), backed up |
| [sample-secret](../apps/sample-secret/) | **Disabled.** SOPS test whose age key is lost; candidate for removal | – | – | – | – |

Exact image versions live in each app's YAML (Renovate bumps them). Cluster services
that aren't apps (Tailscale operator, Flux alerts) are in `infrastructure/`; see
[architecture](architecture.md#how-things-get-deployed).

## Adding an app

```bash
make new-app NAME=whoami IMAGE=traefik/whoami:v1.11.0 PORT=80
```

This creates `apps/whoami/` (Namespace, Deployment, Service, Tailscale Ingress),
lists it in `apps/kustomization.yaml`, and adds a row to this table. Then:

1. Edit `apps/whoami/whoami.yaml`: resources, env, volumes, `nodeSelector` if it needs one.
2. Fill in the row above (what it does, node, data).
3. Add a Homepage card in `apps/homepage/homepage.yaml` and bump `homelab/config-rev`
   (`make new-app` prints a snippet).
4. `make lint`, then a server-side dry run: `make dry-run`.
5. Open a PR (or ask before pushing to `main`); Flux deploys it after merge.
6. Verify the pod and URL, run `make status`, and update [architecture](architecture.md).
