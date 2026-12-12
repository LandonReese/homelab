# Homelab: instructions for AI assistants

This repo **is** the homelab: two Arch Linux servers running k3s, managed by Flux.
Pushing to `main` deploys. Start with these docs, then verify against the live servers.

| Read | For |
|---|---|
| `docs/README.md` | index of all docs and which one owns what |
| `docs/architecture.md` | the blueprint: hosts, what runs where, access, data |
| `docs/apps.md` | app catalog, one row per `apps/<name>/` (lint-enforced) |
| `inventory/homelab.env` | single source of truth for IPs, hostnames, versions, domains |
| `docs/decisions.md` | why things are the way they are, plus open decisions |
| `docs/secrets.md` | where every secret lives (values are never in git) |
| `docs/rebuild.md` | disaster recovery |
| latest `docs/audits/*.md` | known risks and their status |

Use the `homelab` skill (`.claude/skills/homelab/SKILL.md`) for status checks, changes and blueprint upkeep.

## Access

- `ssh server1` (192.168.1.50, k3s server) and `ssh server2` (192.168.1.51, agent), user `landon`, key auth.
- kubectl only on server1: `ssh server1 'export KUBECONFIG=~/.kube/config; kubectl …'`.
- **No passwordless sudo.** Anything needing root: write the command, and the user runs it in their own terminal (`ssh -t serverN sudo …`).
- Health and drift check (read-only, run from the desktop): `make status` (`./scripts/check-state.sh`).
- Lint before every commit: `make lint` (same checks as the pre-commit hook and GitHub Actions). Run `make` to list all tasks.

## Hard rules

1. **Public repo: never commit secrets**, whether tokens, keys, passwords, `.env` contents, tunnel JSON or kubeconfig. Not even encrypted. Secrets enter the cluster by `kubectl create secret` run by the user. Never echo secret values into the conversation, and redact them when reading configs.
2. **Ask before pushing to `main`** if the change touches `clusters/`, `infrastructure/` or `apps/`, because Flux applies it within minutes. Docs and scripts can be pushed when the user has asked for the work.
3. **Ask before restarting, deleting or scaling** workloads, services or containers, even "harmless" ones like a pod restart. davecs.com and csgo-hub.com are public and in use.
4. Pin versions (images, charts, k3s, Flux). No `:latest`.
5. A change isn't done until it's verified live (`check-state.sh` plus a look at the specific resource) **and** the blueprint is updated in the same commit: `docs/architecture.md`, `inventory/homelab.env` when host facts change, and `docs/decisions.md` for a choice.
6. Host-level changes go into `hosts/setup-host.sh` / `hosts/templates/`, so a rebuild reproduces them. Never hand-edit a server without also encoding the change here.
7. **`make lint` must pass** before committing. Fix the cause; don't loosen `.yamllint.yaml`, `.markdownlint-cli2.yaml` or `.shellcheckrc` to make a finding go away unless the user agrees.

## Layout

```text
clusters/my-homelab/   Flux entrypoint: flux-system/, infrastructure.yaml, apps.yaml
infrastructure/        cluster services (tailscale-operator HelmRelease)
apps/<name>/           one folder per tool; list it in apps/kustomization.yaml
hosts/                 setup-host.sh, package lists, systemd/config templates
scripts/               lint.sh, new-app.sh, check-state.sh, backup-secrets.sh, create-ops-secrets.sh, bootstrap-cluster.sh
docs/                  README.md index, blueprint, app catalog, runbooks, decisions, audits/
.github/workflows/     lint on every push and PR
Makefile               entry point for everyday tasks (`make` lists them)
docker/media-server/   legacy docker filebrowser on server1 :3333 (superseded by apps/filebrowser, now FileBrowser Quantum)
media/                 gitignored. 107 GB of data on server1, never commit
```

## Adding a tool (the common request)

1. `make new-app NAME=<name> IMAGE=<repo/image:pinned-tag> PORT=<port>`. It writes `apps/<name>/` (Namespace, Deployment, Service, Tailscale Ingress for `https://<name>.tail2d1c89.ts.net`), lists it in `apps/kustomization.yaml` and adds a row to `docs/apps.md`.
2. Fill in the TODOs: resources, env, volumes, `nodeSelector`, and the `docs/apps.md` row. Add a card to the Homepage ConfigMap in `apps/homepage/homepage.yaml` (bump `homelab/config-rev`).
3. Validate: `make lint` and `make dry-run`.
4. Ask before pushing (or open a PR) → merge → trigger a reconcile → verify the pod, the URL and `make status` → update docs/architecture.md.
