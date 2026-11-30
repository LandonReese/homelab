# Secrets inventory

**This repo is public. No secret value is ever committed, encrypted or not.**
Every secret lives in exactly one of the places below. `scripts/backup-secrets.sh` gathers
all of them into one gpg-encrypted bundle, which you store off the servers.

| Secret | Lives on | Bundle path | How to re-create if lost |
|---|---|---|---|
| k3s cluster token | server1 `/var/lib/rancher/k3s/server/token` | `k3s/token` | A new install makes one. Every agent must then rejoin with it |
| Flux deploy key (read-only) | server1 `~/.ssh/flux-homelab-deploy`, k8s `flux-system/flux-system` | `flux/` | `ssh-keygen`, then add the key at GitHub → homelab → Settings → Deploy keys |
| csgo-hub deploy key | k8s `flux-system/csgo-hub-deploy-key` | `k8s/` | same procedure, on the csgo-hub repo |
| Tailscale operator OAuth | k8s `tailscale/operator-oauth` | `k8s/` | Tailscale admin → Settings → OAuth clients (Devices Core + Auth Keys, tag `tag:k8s-operator`) |
| communication-hub app secrets | k8s `communication-hub/communication-hub-secrets` | `k8s/` | values come from the app; see the Communication-Hub repo |
| GHCR pull secret | k8s `communication-hub/ghcr-pull` | `k8s/` | GitHub PAT with `read:packages` → `kubectl create secret docker-registry` |
| Tunnel davecs.com | server1 `/etc/cloudflared/<id>.json` | `cloudflared/server1/` | `cloudflared tunnel token` / re-create the tunnel in Cloudflare |
| Tunnel csgo-hub | server2 `~/.cloudflared/<id>.json`, `cert.pem` | `cloudflared/server2/` | same |
| csgo-hub env (DB password…) | server2 `~/csgo-hub/.env` | `env/csgo-hub.env` | see `.env.example` in that repo |
| legacy filebrowser env | server1 `~/homelab/docker/media-server/.env` | `env/media-server.env` | optional |
| csfloat-watch API key, Discord webhook + bot token | k8s `csfloat-watch/csfloat-watch` (`CSFLOAT_API_KEY`, `DISCORD_WEBHOOK_URL`, `DISCORD_BOT_TOKEN`) | `k8s/` | CSFloat → profile → Developers; Discord channel → Integrations → Webhooks; discord.com/developers → app → Bot → Reset Token |
| csfloat-watch image pull | k8s `csfloat-watch/ghcr-pull` (docker-registry, ghcr.io) | `k8s/` | GitHub → Settings → Developer settings → Tokens (classic), scope `read:packages` only |
| Headlamp admin token | k8s `headlamp/headlamp-admin-token` | (none) | regenerated automatically |
| Filebrowser admin password | Filebrowser DB (PVC) | (none) | printed in the pod log on first start |

**Known gaps**
- `communication-hub/ghcr-pull` likely holds an expired token: copying it to csfloat-watch could not pull (2026-11-30). Communication-hub only runs because its images are cached, so a redeploy or new node will fail to pull. Refresh it with a new PAT.
- The csgo-hub k8s copy expects `csgo-hub/csgo-hub-secrets` and `csgo-hub/ghcr-pull-secret`, which have never existed.
- `apps/sample-secret/secret.sops.yaml` is encrypted to an age key that no longer exists, so it is disabled.
- Tailscale node keys on the servers expire (180 days by default). Disable key expiry for both servers in the admin console.

When you add a secret, add a row here, add it to `K8S_SECRETS` in `scripts/backup-secrets.sh` if it's a k8s Secret, and take a fresh backup.
