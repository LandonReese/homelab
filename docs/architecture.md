# Homelab blueprint

> The intended state of the homelab. `scripts/check-state.sh` compares the live
> servers with it. Host facts (IPs, versions, domains) live in
> [`inventory/homelab.env`](../inventory/homelab.env); this page explains them.
> **Last verified:** 2026-11-30 (check-state: 51 pass, 4 warn, 0 fail)

## Overview

```mermaid
flowchart LR
  subgraph Internet
    CF[Cloudflare edge]
    GH[GitHub<br/>LandonReese/*]
  end
  subgraph Tailnet["Tailnet tail2d1c89.ts.net (private)"]
    YOU[Your devices<br/>mercury, phone…]
  end
  subgraph LAN["LAN 192.168.1.0/24"]
    subgraph S1["server1 · landonserver1 · .50 · k3s server"]
      T1[Traefik :80/:443]
      CH[davecs: The 0.007 Collection]
      UI[Homepage · Headlamp · Files · csfloat-watch]
      REPO1[(restic repo: server2's data)]
      TSO[Tailscale operator + proxies]
      CFD1[cloudflared (system)]
      JF[Jellyfin :8096]
      MU[media-uploader :8095]
    end
    subgraph S2["server2 · landonserver2 · .51 · k3s agent"]
      OPS[Gatus · Beszel hub · GlitchTip]
      REPO2[(restic repo: server1's data)]
      CSG[csgo-hub (docker compose) :80]
      CFD2[cloudflared (user)]
    end
  end
  CF -- davecs.com --> CFD1 --> T1 --> CH
  CF -- csgo-hub.com --> CFD2 --> CSG
  YOU -- home/cluster/files.* --> TSO --> UI
  GH -- Flux pulls (deploy key) --> S1
  OPS -- alerts (Gatus, Flux, Beszel) --> DC[Discord]
```

Kubernetes pods can run on either node. The diagram shows where each app is
pinned or where its data lives.

## Hosts

| | server1 | server2 |
|---|---|---|
| Hostname / IP | `landonserver1` / 192.168.1.50 (static, NetworkManager) | `landonserver2` / 192.168.1.51 (static) |
| Hardware | OptiPlex 7060, i5-8600T 6c, 16 GB | OptiPlex 7050, i5-6500 4c, 16 GB |
| Disks | nvme: `/` 32 G, **205 G spare partition `nvme0n1p3` (unused)**; sda 466 G `/home` | sda: `/` 32 G, `/home` 202 G (nearly empty) |
| OS | Arch Linux, rolling; updated by hand (no auto-updates) | same |
| k3s role | server (control plane, sqlite datastore) | agent → `https://192.168.1.50:6443` |
| Host services | k3s, docker, tailscaled, cloudflared (system, `/etc/cloudflared`), jellyfin, media-uploader | k3s-agent, docker, tailscaled, cloudflared (user `landon`, `~/.cloudflared`) |
| Tailscale | `--accept-dns=false --snat-subnet-routes=false` | same |

## How things get deployed

| What | Defined in | Applied by |
|---|---|---|
| Flux itself | `clusters/my-homelab/flux-system/` | `bootstrap-cluster.sh` once, then Flux updates itself |
| Tailscale operator | `infrastructure/tailscale-operator/` | Flux (`infrastructure` Kustomization) |
| davecs (The 0.007 Collection) | code `LandonReese/davecs` (CI → ghcr.io); manifest `apps/davecs` | Flux. Deploy a new version by bumping the image sha tag |
| Homepage, Headlamp, FileBrowser Quantum, Gatus, Beszel, GlitchTip, backups | `apps/*` | Flux (`apps` Kustomization) |
| Flux → Discord alerts | `infrastructure/flux-alerts/` | Flux (`infrastructure` Kustomization) |
| Their Secrets | `scripts/create-ops-secrets.sh` | you, once (values never in git) |
| Version bumps | `renovate.json` | Renovate GitHub app opens PRs (Saturdays); you merge |
| csfloat-watch | code `LandonReese/CounterStrike` → `csfloat-watch/` (CI → ghcr.io); manifest `apps/csfloat-watch` | Flux. Deploy a new version by bumping the image sha tag |
| csgo-hub (live site) | `~/csgo-hub/docker-compose.yml` on server2 | docker compose (`restart: always`) |
| Host config | `hosts/setup-host.sh` + `hosts/templates/` | you, with sudo |

## Access

| Address | Reaches | Who |
|---|---|---|
| https://home.tail2d1c89.ts.net | Homepage (landing page) | tailnet only |
| https://cluster.tail2d1c89.ts.net | Headlamp (token login, cluster-admin) | tailnet only |
| https://files.tail2d1c89.ts.net | FileBrowser Quantum → `/home/landon/homelab/media` on server1 | tailnet only |
| https://status.tail2d1c89.ts.net | Gatus: uptime of sites, host services, tools and nightly backups → Discord | tailnet only |
| https://beszel.tail2d1c89.ts.net | Beszel: CPU/RAM/disk/temps per server, docker containers, alerts | tailnet only |
| https://glitchtip.tail2d1c89.ts.net | GlitchTip: server-side error tracking (Sentry SDK DSNs) | tailnet only |
| https://csfloat-watch.tail2d1c89.ts.net | csfloat-watch: CSFloat search URLs → Discord alerts (also a Discord bot: `!add` `!remove` `!list`) | tailnet only |
| https://davecs.com | The 0.007 Collection, `apps/davecs` (via server1 tunnel → Traefik); also `museum.tail2d1c89.ts.net` | public |
| https://csgo-hub.com | csgo-hub docker frontend (via server2 tunnel) | public |
| http://192.168.1.50:8095 / :8096 | media-uploader / Jellyfin | LAN only |
| `ssh server1` / `ssh server2` | hosts (key auth, user `landon`) | LAN; tailnet IPs also work |

## Data (not in git: back up separately)

| Data | Where | Size (2026-11-30) |
|---|---|---|
| Media library | server1 `/home/landon/homelab/media` | 107 GB |
| CS2 museum cache (SQLite: items, every copy's float, item images; sold items stay as past exhibits) | PVC `davecs/davecs-data` | 2 GiB claim |
| csgo-hub Postgres (live) | docker volume `postgres_data` on server2 | – |
| Jellyfin config/metadata | server1 `/var/lib/jellyfin` | – |
| csfloat-watch watches + seen IDs (SQLite) | PVC `csfloat-watch/csfloat-watch-data` | 1 GiB claim |
| FileBrowser Quantum users DB + index | PVC `filebrowser/filebrowser-data` (server1) | 2 GiB claim |
| Gatus history, Beszel metrics | PVCs `gatus/gatus-data`, `beszel/beszel-data` (server2) | 1 + 2 GiB claims |
| GlitchTip Postgres + uploads | PVCs in `glitchtip` (server2) | 5 + 1 GiB claims, 30-day retention, not backed up |
| k3s cluster state | server1 `/var/lib/rancher/k3s/server/db` (sqlite) | rebuilt by Flux, not needed |

### Backups (`apps/backup`, since 2026-12-03)

restic, nightly, each server to the **other** server (restic encrypts; password in `backup/restic`):

| Job (UTC) | Runs on | Backs up | Repo |
|---|---|---|---|
| 03:00 `dump-csgo-hub` | server2 | `pg_dump -Fc` of the csgo-hub database → server2 `/home/landon/backups/dumps` | (input to the next job) |
| 03:15 `backup-server1` | server1 | `/var/lib/jellyfin` (minus transcodes/cache), all local-path PVCs on server1 | `repo-on-server2` → server2 `/home/landon/backups/restic/server1` |
| 03:45 `backup-server2` | server2 | the dumps, all local-path PVCs on server2 except live Postgres dirs | `repo-on-server1` → server1 `/home/landon/backups/restic/server2` |

Keeps 7 daily, 4 weekly, 6 monthly snapshots, then runs `restic check`. Each job reports to Gatus
(`backups` group); a failure or a missed night alerts Discord. **Not covered:** the media library
(107 GB, judged replaceable) and any offsite copy (Backblaze B2 is the planned next step).
Restore: docs/rebuild.md section 5.

## Power loss behaviour

Both machines switch themselves back on when power returns. The BIOS AC-recovery
setting is evidently on, because unclean boots on Jul 11, Jul 20, Jul 28 and
Nov 19 2026 all recovered without anyone touching them. Boot order: NetworkManager →
`network-online` (~11 s) → k3s / k3s-agent, docker → pods. Every host service is
enabled at boot and restarts on failure. Docker apps use `restart: always`. Pods
are recreated by k3s. Total time from power-on to services up is about 1.5–3 min.
Risks are listed in the audit.
