# Decisions log

Newest first. One entry per decision: what, why, and what would change it.

## 2026-12-12: davecs.com becomes The CS2 Skin Museum; communication-hub is retired

The museum (`LandonReese/davecs`, `apps/davecs`) syncs the public Steam inventory into a SQLite cache
that never deletes rows, so the collection grows and sold items stay as past exhibits. It runs in
Flux like csfloat-watch (private CI image, sha tags bumped by hand). It first goes live on the tailnet
(`museum`) for a check, then takes over davecs.com through the existing tunnel and Traefik. Then
communication-hub is deleted with all its data, at Landon's choice (no archive kept).

## 2026-12-12: Lint everything in one script; CI + pre-commit run the same thing

`scripts/lint.sh` runs yamllint, kustomize + kubeconform (Kubernetes and Flux CRD schemas, at the
cluster's k3s minor version), shellcheck, gitleaks, markdownlint and an app-catalog check. Pre-commit,
`make lint` and GitHub Actions all call it, so they can't disagree. Linter configs match the existing
style instead of reformatting manifests (a reformat would redeploy every app). Push to `main` = deploy,
so CI is a gate only if it's a required check on `main`. Revisit if a check is too slow for pre-commit.

## 2026-12-03: Backups = restic, server-to-server, media excluded, offsite later

Nightly restic CronJobs in k8s (no host sudo needed, versioned in git) back up each server to a
rest-server on the other one. App databases are backed up as `pg_dump` files, not raw data dirs.
The 107 GB media library is left out (replaceable, and it would fill server2). No offsite copy yet:
a fire or theft still loses everything. Next step: `restic copy` to Backblaze B2 (~$1/month).

## 2026-12-03: Monitoring = Gatus + Beszel + Flux alerts, all to one Discord channel

Gatus (config-as-code checks, plus heartbeats from the backup jobs) over Uptime Kuma, which is
configured in its UI and so can't live in git. Beszel for host metrics instead of Prometheus+Grafana,
which would cost ~1-2 GB RAM for two nodes. Flux's notification-controller reports failed reconciles,
because GitOps once sat broken for ~6 months unnoticed. All of it runs on server2 so it can still
alert when server1 (the control plane) is down.

## 2026-12-03: GlitchTip for error tracking, tailnet-only

Sentry-compatible and light (GlitchTip 7: one process, no Valkey). Tailnet-only means only
server-side errors arrive; browser errors from davecs.com/csgo-hub.com would need a public ingest
hostname on a tunnel. Errors are kept 30 days and are not backed up.

## 2026-12-03: FileBrowser Quantum replaces Filebrowser

Upstream Filebrowser was archived 2026-09-01. Quantum is the maintained fork with the same workflow,
at the same `files` URL. Accounts were not migrated (only `admin` existed).

## 2026-12-03: Renovate opens version-bump PRs

Everything is pinned (rule 4), so nothing updates unless bumped. Renovate (GitHub app, nothing on
the servers) opens PRs on Saturdays. CI-built app images and Postgres majors are excluded.

## 2026-12-02: csgo-hub stays on docker compose; the k8s copy is removed

The compose stack on server2 serves csgo-hub.com. The Flux-synced `deploy/k8s` copy never ran
(its Secrets never existed), so it is gone from both repos, along with the `csgo-hub-apps` sync and its deploy key.
Revisit if the site needs more than one host. The old manifests are in csgo-hub's git history.

## 2026-11-30: Rebuild = Arch install + `setup-host.sh` + `bootstrap-cluster.sh`

Host config lives in bash scripts (no Ansible). There are only two hosts, the scripts can be
re-run safely, and they're readable without extra tooling. Revisit if a third host is added.

## 2026-11-30: Secrets stay out of git and go in a gpg bundle

The repo is public. SOPS was half set up, but its age key is lost and Flux decryption was
never configured. For now: `backup-secrets.sh` → one gpg (AES256) file kept off-site.
A later option is SOPS + a new age key with Flux decryption, so k8s Secrets live in git encrypted.

## 2026-11-30: Dashboard = Homepage + Headlamp + Filebrowser, tailnet-only (Filebrowser → Quantum 2026-12-03)

Off-the-shelf tools configured through Flux, reachable only through Tailscale operator
Ingress (`*.tail2d1c89.ts.net`, automatic HTTPS). Public exposure stays limited to the two
Cloudflare tunnels.

## 2026-11-30: Flux pulls homelab over SSH with a read-only deploy key

The old HTTPS token had been revoked, which silently froze GitOps for about 6 months.
A deploy key is scoped to this one repo and never expires.

## Open

- **Alerts have no destination yet (2026-12-12).** No Discord channel for now, so Gatus, Flux and Beszel
  record problems but notify no one: check https://status.tail2d1c89.ts.net or `make status`. Add a webhook
  with `./scripts/create-ops-secrets.sh --discord`.
- **communication-hub → Flux.** It's applied by hand today. Its repo pins frontend `:latest`, but
  the cluster runs `voice-202605162252`, so pin tags before handing it to Flux (needs a deploy key; the repo is private).
- **Offsite backups.** Backblaze B2 bucket + `restic copy` from both repos. Needs your B2 account.
- **Legacy docker filebrowser** on server1 :3333 is also archived upstream: retire it?
- ~~**csgo-hub Postgres listens on server2's LAN :5432**~~ Done: it now binds to 127.0.0.1, and since 2026-12-12 the `dump-csgo-hub` job uses host networking to reach it (it had failed every night since the change).
- **Spare disks.** server1 `nvme0n1p3` (205 G, unused) and server2 `/home` (191 G free) could hold
  local-path storage and backups.
