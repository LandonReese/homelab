# homelab

Landon's two-server home lab: Arch Linux + k3s, managed by Flux from this repo.
**Push to `main` = deploy.** The landing page is at https://home.tail2d1c89.ts.net (tailnet only).

| | |
|---|---|
| All docs, and which one to update | [docs/README.md](docs/README.md) |
| Blueprint (what runs where, access, data) | [docs/architecture.md](docs/architecture.md) |
| App catalog | [docs/apps.md](docs/apps.md) |
| Rebuild from scratch | [docs/rebuild.md](docs/rebuild.md) |
| Secrets (never in git) | [docs/secrets.md](docs/secrets.md) |
| Decisions and open questions | [docs/decisions.md](docs/decisions.md) |
| Audits | [docs/audits/](docs/audits/) |
| Host facts (IPs, versions) | [inventory/homelab.env](inventory/homelab.env) |

## Everyday commands

Run `make` to list them. The main ones:

```bash
make lint            # check YAML, manifests, shell scripts, secrets, docs, app catalog
make status          # is everything up and matching the blueprint? (read-only)
make dry-run         # would the cluster accept what's in the repo? (read-only)
make new-app NAME=foo IMAGE=repo/foo:1.2.3 PORT=8080   # scaffold a new app
make backup-secrets  # refresh the encrypted secrets bundle (after any secret change)
```

First time on a new machine: `make setup-dev` installs the lint tools and a pre-commit hook.
The same checks run in GitHub Actions on every push and pull request.

## Making a change

1. Branch, edit, `make lint` (the pre-commit hook runs it too).
2. For `apps/`, `infrastructure/` or `clusters/`: `make dry-run`, then open a pull request.
3. Merge to `main`. Flux applies it within minutes.
4. Check it with `make status`, and update the docs that own what changed ([docs/README.md](docs/README.md)).

## Rebuild in short

1. Install Arch with user `landon`.
2. Clone this repo and decrypt the secrets bundle.
3. `sudo ./hosts/setup-host.sh server1|server2 <secrets> --apply-network`
4. `./scripts/bootstrap-cluster.sh <secrets>` on server1.
5. Restore data.
6. `make status`

Details: [docs/rebuild.md](docs/rebuild.md).

## AI helper

Open Claude Code in this folder. It reads [CLAUDE.md](CLAUDE.md) and the `homelab` skill, so you
can ask for things like "status", "add <tool> to my dashboard", or "what changed since the blueprint?".
It keeps the docs in step with the servers.
