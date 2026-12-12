# Audit 2026-11-30: power loss and recovery

**Question:** when power drops, do both servers come back and resume their work without help?

**Answer: yes, with gaps.** Boot logs show unattended recoveries from unclean power-offs
on Jul 11, Jul 20, Jul 28 and Nov 19 (both boxes booted at the same second, with no
shutdown record). Every host service is enabled, k3s recreates pods, and docker apps
use `restart: always`. On Nov 19 the outage coincided with a router change to the
`192.168.1.x` subnet, and fixing that took manual work (`~/fix-net.sh`).

## What resumes automatically ✅

| Host | Starts at boot |
|---|---|
| both | sshd, NetworkManager (static IP), timesyncd, docker, tailscaled (logged in), cloudflared |
| server1 | k3s server → all k8s workloads, jellyfin, media-uploader, docker filebrowser (`unless-stopped`) |
| server2 | k3s-agent (retries until server1 is up), csgo-hub compose stack, cloudflared (waits for :80) |

The kernel matches the installed modules on both, so a reboot won't break networking
or k3s modules. Time sync is on, and there are no failed units.

## Risks, ranked

| # | Risk | Impact | Fix | Status |
|---|---|---|---|---|
| 1 | **Router changes subnet or IPs** (happened Nov 19) | every hard-coded IP breaks: tunnel, agent join, dashboard | DHCP reservations for .50/.51 in the router, plus static IPs on the hosts. IPs now live only in `inventory/homelab.env` and setup-host renders them | router: **you** (reachable remotely: `ssh -L 8443:192.168.1.1:443 server1`); repo: done |
| 2 | **Tailscale node-key expiry** on the servers | after ≤180 days the servers drop off the tailnet and need an interactive login | admin console → Machines → each server → *Disable key expiry* | done (verified 2026-12-03) |
| 3 | **No UPS** | 4 unclean power-offs this year. Postgres (2 DBs) and ext4 usually recover, but a corrupted DB has no backup | small UPS + `nut` for a clean shutdown | open |
| 4 | **No backups** of data or secrets | a disk loss = data loss; secrets lost = re-create every tunnel/key | `scripts/backup-secrets.sh` now (secrets); data backups next (restic → server2 `/home` + offsite) | 2026-12-03: data backups live (restic cross-node, media excluded, no offsite yet); secrets: re-run after the new secrets |
| 5 | server1 `/home` is a separate disk without `nofail` | if that disk dies, server1 stops in emergency mode: cluster down, no SSH | add `nofail,x-systemd.device-timeout=30s` (setup-host.sh does this) | **needs sudo** |
| 6 | server2 `/` 75% full (32 G partition) | k8s image GC at 85%, evictions near 90%. Image re-pulls after boot can tip it over | prune old docker images/containers; later move `/var/lib/rancher` + docker to the big partitions | 2026-12-03: had reached 83%; pruned 135 dangling images → 42%. Move to big partition still open |
| 7 | server1 is the only control plane | if server1 doesn't boot, nothing can be managed (server2 pods keep running) | accepted for 2 nodes; rebuild path documented | accepted |
| 8 | Port 80 on server2 is claimed by both Traefik (svclb) and the docker csgo frontend | LAN `:80` → Traefik; the tunnel uses `localhost:80` → docker. Works, but depends on iptables vs docker-proxy precedence | move csgo-hub into k8s, or bind the docker frontend to `127.0.0.1:8081` | open |
| 9 | cloudflared server1 had `Restart=on-failure` | a clean exit wouldn't restart | template now `Restart=always` (applies on next setup-host run) | repo: done |
| 10 | `archlinux-keyring-wkd-sync` fails hourly on server1 | `pacman -Syu` may later fail on signatures | `sudo pacman -Sy archlinux-keyring` | resolved: sync succeeds again (checked 2026-12-03) |
| 11 | Leftovers from the old network: 10 exited docker containers, `~/.cloudflared/config-communication-hub.yml` pointing at .4.50 | clutter, confusion | `docker container prune`; delete the stale file | done 2026-12-03 (11 containers, 817 MB) |
| 12 | server2 had `pacman -Syu` on 2026-11-30 07:33 (kernel 7.0.3 → 7.3.6) and **has not rebooted**; server1 was not upgraded | running kernel has no modules on disk (module loads fail); tailscaled still runs the old binary; the nodes are on different versions | controlled reboot of server2 (also tests power-loss recovery); upgrade server1 the same way, one node at a time | 2026-12-03: server1 now also has 7.3.6 installed and runs 7.0.3. Both need a reboot: **you** |

## Not verifiable from the OS

- BIOS **AC Recovery = Power On**. The evidence says it's on. Confirm in BIOS (F2 → Power Management → AC Recovery) on both boxes.
- Router behaviour after an outage (does it come up before the servers finish booting?). k3s-agent and cloudflared keep retrying, so order doesn't matter.
