# Homelab: instructions for AI assistants

This repo **is** the homelab: two Arch Linux servers running k3s, managed by Flux.
Pushing to `main` deploys. Start with these docs, then verify against the live servers.

| Read | For |
|---|---|
| `docs/architecture.md` | the blueprint: hosts, what runs where, access, data |
| `inventory/homelab.env` | single source of truth for IPs, hostnames, versions, domains |
| `docs/decisions.md` | why things are the way they are, plus open decisions |
| `docs/secrets.md` | where every secret lives (values are never in git) |
| `docs/rebuild.md` | disaster recovery |
| latest `docs/audit-*.md` | known risks and their status |

Use the `homelab` skill (`.claude/skills/homelab/SKILL.md`) for status checks, changes and blueprint upkeep.

## Access
- `ssh server1` (192.168.1.50, k3s server) and `ssh server2` (192.168.1.51, agent), user `landon`, key auth.
- kubectl only on server1: `ssh server1 'export KUBECONFIG=~/.kube/config; kubectl …'`.
- **No passwordless sudo.** Anything needing root: write the command, and the user runs it in their own terminal (`ssh -t serverN sudo …`).
- Health and drift check (read-only, run from the desktop): `./scripts/check-state.sh`.

## Hard rules
1. **Public repo: never commit secrets**, whether tokens, keys, passwords, `.env` contents, tunnel JSON or kubeconfig. Not even encrypted. Secrets enter the cluster by `kubectl create secret` run by the user. Never echo secret values into the conversation, and redact them when reading configs.
2. **Ask before pushing to `main`** if the change touches `clusters/`, `infrastructure/` or `apps/`, because Flux applies it within minutes. Docs and scripts can be pushed when the user has asked for the work.
3. **Ask before restarting, deleting or scaling** workloads, services or containers, even "harmless" ones like a pod restart. davecs.com and csgo-hub.com are public and in use.
4. Pin versions (images, charts, k3s, Flux). No `:latest`.
5. A change isn't done until it's verified live (`check-state.sh` plus a look at the specific resource) **and** the blueprint is updated in the same commit: `docs/architecture.md`, `inventory/homelab.env` when host facts change, and `docs/decisions.md` for a choice.
6. Host-level changes go into `hosts/setup-host.sh` / `hosts/templates/`, so a rebuild reproduces them. Never hand-edit a server without also encoding the change here.

## Layout
```
clusters/my-homelab/   Flux entrypoint: flux-system/, infrastructure.yaml, apps.yaml
infrastructure/        cluster services (tailscale-operator HelmRelease)
apps/<name>/           one folder per tool; list it in apps/kustomization.yaml
hosts/                 setup-host.sh, package lists, systemd/config templates
scripts/               check-state.sh, backup-secrets.sh, create-ops-secrets.sh, bootstrap-cluster.sh
docs/                  blueprint, runbooks, decisions, audits
docker/media-server/   legacy docker filebrowser on server1 :3333 (superseded by apps/filebrowser, now FileBrowser Quantum)
media/                 gitignored. 107 GB of data on server1, never commit
```

## Adding a tool (the common request)
1. `apps/<name>/<name>.yaml` + `kustomization.yaml`: Namespace, Deployment (pinned image, resources), Service, and a Tailscale Ingress (`ingressClassName: tailscale`, `tls.hosts: [<name>]`) for `https://<name>.tail2d1c89.ts.net`.
2. Add it to `apps/kustomization.yaml`, and add a card to the Homepage ConfigMap in `apps/homepage/homepage.yaml` (bump `homelab/config-rev`).
3. Validate it: `kubectl kustomize apps`, plus a server-side dry run (`… | ssh server1 'KUBECONFIG=~/.kube/config kubectl apply --dry-run=server -f -'`).
4. Ask before pushing → push → trigger a reconcile → verify the pod, the URL and `check-state.sh` → update docs/architecture.md.
