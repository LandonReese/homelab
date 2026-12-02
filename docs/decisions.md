# Decisions log

Newest first. One entry per decision: what, why, and what would change it.

### 2026-12-02: csgo-hub stays on docker compose; the k8s copy is removed
The compose stack on server2 serves csgo-hub.com. The Flux-synced `deploy/k8s` copy never ran
(its Secrets never existed), so it is gone from both repos, along with the `csgo-hub-apps` sync and its deploy key.
Revisit if the site needs more than one host. The old manifests are in csgo-hub's git history.

### 2026-11-30: Rebuild = Arch install + `setup-host.sh` + `bootstrap-cluster.sh`
Host config lives in bash scripts (no Ansible). There are only two hosts, the scripts can be
re-run safely, and they're readable without extra tooling. Revisit if a third host is added.

### 2026-11-30: Secrets stay out of git and go in a gpg bundle
The repo is public. SOPS was half set up, but its age key is lost and Flux decryption was
never configured. For now: `backup-secrets.sh` → one gpg (AES256) file kept off-site.
A later option is SOPS + a new age key with Flux decryption, so k8s Secrets live in git encrypted.

### 2026-11-30: Dashboard = Homepage + Headlamp + Filebrowser, tailnet-only
Off-the-shelf tools configured through Flux, reachable only through Tailscale operator
Ingress (`*.tail2d1c89.ts.net`, automatic HTTPS). Public exposure stays limited to the two
Cloudflare tunnels. Filebrowser upstream was archived on 2026-09-01: replacement pending.

### 2026-11-30: Flux pulls homelab over SSH with a read-only deploy key
The old HTTPS token had been revoked, which silently froze GitOps for about 6 months.
A deploy key is scoped to this one repo and never expires.

### Open
- **communication-hub → Flux.** It's applied by hand today. Its repo pins frontend `:latest`, but
  the cluster runs `voice-202605162252`, so pin tags before handing it to Flux (needs a deploy key; the repo is private).
- **Spare disks.** server1 `nvme0n1p3` (205 G, unused) and server2 `/home` (191 G free) could hold
  local-path storage and backups.
