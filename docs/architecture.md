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
      CH[communication-hub]
      UI[Homepage · Headlamp · Filebrowser · csfloat-watch]
      TSO[Tailscale operator + proxies]
      CFD1[cloudflared (system)]
      JF[Jellyfin :8096]
      MU[media-uploader :8095]
    end
    subgraph S2["server2 · landonserver2 · .51 · k3s agent"]
      CSG[csgo-hub (docker compose) :80]
      CFD2[cloudflared (user)]
    end
  end
  CF -- davecs.com --> CFD1 --> T1 --> CH
  CF -- csgo-hub.com --> CFD2 --> CSG
  YOU -- home/cluster/files.* --> TSO --> UI
  GH -- Flux pulls (deploy key) --> S1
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
| Homepage, Headlamp, Filebrowser | `apps/*` | Flux (`apps` Kustomization) |
| csfloat-watch | code `LandonReese/CounterStrike` → `csfloat/watcher` (CI → ghcr.io); manifest `apps/csfloat-watch` | Flux. Deploy a new version by bumping the image sha tag |
| csgo-hub (k8s copy) | `LandonReese/csgo-hub` → `deploy/k8s` | Flux (`csgo-hub-apps`). **Broken:** Secrets missing, see decisions |
| communication-hub | `LandonReese/Communication-Hub` → `deploy/k8s` | **by hand** (`kubectl apply -k`). Not in Flux yet |
| csgo-hub (live site) | `~/csgo-hub/docker-compose.yml` on server2 | docker compose (`restart: always`) |
| Host config | `hosts/setup-host.sh` + `hosts/templates/` | you, with sudo |

## Access

| Address | Reaches | Who |
|---|---|---|
| https://home.tail2d1c89.ts.net | Homepage (landing page) | tailnet only |
| https://cluster.tail2d1c89.ts.net | Headlamp (token login, cluster-admin) | tailnet only |
| https://files.tail2d1c89.ts.net | Filebrowser → `/home/landon/homelab/media` on server1 | tailnet only |
| https://csfloat-watch.tail2d1c89.ts.net | csfloat-watch: CSFloat search URLs → Discord alerts (also a Discord bot: `!add` `!remove` `!list`) | tailnet only |
| https://davecs.com | communication-hub (via server1 tunnel → Traefik) | public |
| https://csgo-hub.com | csgo-hub docker frontend (via server2 tunnel) | public |
| http://192.168.1.50:8095 / :8096 | media-uploader / Jellyfin | LAN only |
| `ssh server1` / `ssh server2` | hosts (key auth, user `landon`) | LAN; tailnet IPs also work |

## Data (not in git: back up separately)

| Data | Where | Size (2026-11-30) |
|---|---|---|
| Media library | server1 `/home/landon/homelab/media` | 107 GB |
| communication-hub Postgres + uploads | PVCs (local-path) on server2 | 5 + 10 GiB claims |
| csgo-hub Postgres (live) | docker volume `postgres_data` on server2 | – |
| Jellyfin config/metadata | server1 `/var/lib/jellyfin` | – |
| csfloat-watch watches + seen IDs (SQLite) | PVC `csfloat-watch/csfloat-watch-data` | 1 GiB claim |
| Filebrowser users DB | PVC `filebrowser/filebrowser-db` | 1 GiB claim |
| k3s cluster state | server1 `/var/lib/rancher/k3s/server/db` (sqlite) | rebuilt by Flux, not needed |

**There are no automated backups yet** (see docs/audit-2026-11-30.md).

## Power loss behaviour

Both machines switch themselves back on when power returns. The BIOS AC-recovery
setting is evidently on, because unclean boots on Jul 11, Jul 20, Jul 28 and
Nov 19 2026 all recovered without anyone touching them. Boot order: NetworkManager →
`network-online` (~11 s) → k3s / k3s-agent, docker → pods. Every host service is
enabled at boot and restarts on failure. Docker apps use `restart: always`. Pods
are recreated by k3s. Total time from power-on to services up is about 1.5–3 min.
Risks are listed in the audit.
