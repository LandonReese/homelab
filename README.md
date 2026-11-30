# homelab

Landon's two-server home lab: Arch Linux + k3s, managed by Flux from this repo.
**Push to `main` = deploy.** The landing page is at https://home.tail2d1c89.ts.net (tailnet only).

| | |
|---|---|
| Blueprint (what runs where, access, data) | [docs/architecture.md](docs/architecture.md) |
| Rebuild from scratch | [docs/rebuild.md](docs/rebuild.md) |
| Secrets (never in git) | [docs/secrets.md](docs/secrets.md) |
| Decisions and open questions | [docs/decisions.md](docs/decisions.md) |
| Latest audit | [docs/audit-2026-11-30.md](docs/audit-2026-11-30.md) |
| Host facts (IPs, versions) | [inventory/homelab.env](inventory/homelab.env) |

## Everyday commands (from your desktop)

```bash
./scripts/check-state.sh        # is everything up and matching the blueprint? (read-only)
./scripts/backup-secrets.sh     # refresh the encrypted secrets bundle (do this after any secret change)
```

## Rebuild in short

1. Install Arch with user `landon` → 2. clone this repo and decrypt the secrets bundle →
3. `sudo ./hosts/setup-host.sh server1|server2 <secrets> --apply-network` →
4. `./scripts/bootstrap-cluster.sh <secrets>` on server1 → 5. restore data → 6. `check-state.sh`.

## AI helper

Open Claude Code in this folder. It reads [CLAUDE.md](CLAUDE.md) and the `homelab` skill, so you
can ask for things like "status", "add <tool> to my dashboard", or "what changed since the blueprint?".
It keeps the docs in step with the servers.
