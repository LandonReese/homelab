---
name: homelab
description: Operate and maintain Landon's 2-node k3s homelab from this repo. Use for "status"/"is everything up", adding or changing a tool, investigating an outage or power loss, updating the blueprint after any change, taking a secrets backup, or a rebuild. Keeps docs/architecture.md and inventory/homelab.env matching the live servers.
---

# Homelab maintainer

Read `CLAUDE.md` first: its hard rules (public repo, ask before pushing to cluster paths, ask before restarts, user runs sudo) apply to everything below.

## 1. Status / "is everything OK?"

1. Run `make status` (`./scripts/check-state.sh --quiet`) from the repo root on the desktop.
2. For each FAIL or WARN, dig into the cause. Read-only first:
   - pods: `ssh server1 'export KUBECONFIG=~/.kube/config; kubectl -n <ns> describe pod <p> | tail -20; kubectl -n <ns> logs <p> --tail=50'`
   - flux: `kubectl -n flux-system get gitrepositories,kustomizations,helmreleases`
   - host: `ssh serverN 'systemctl status <unit> --no-pager; journalctl -u <unit> -b --no-pager | tail -40'`
3. Report a short table: what's wrong, its impact, the proposed fix, and who runs it (you vs. the user with sudo). Compare against the latest `docs/audits/*.md` so known issues aren't presented as new.

## 2. Drift: live state vs. blueprint

Run this when asked, and after any change made outside git.

- Host facts: hostname, IPs, k3s version, enabled units, cloudflared hostnames, packages (`pacman -Qqe` vs `hosts/packages/*.txt`). Compare with `inventory/homelab.env`.
- Cluster: `kubectl get ns,deploy,sts,ds,ingress -A`. Anything not defined under `apps/`, `infrastructure/`, the Flux csgo-hub source, or the documented hand-applied communication-hub is drift.
- Fix drift by encoding the change in the repo (preferred) or by reverting live, **with the user's choice**. Then update `docs/architecture.md` and set its "Last verified" line to today's date and the check-state summary.

## 3. Making a change

1. Plan it in terms of repo files: k8s under `apps/` or `infrastructure/`, host under `hosts/`.
2. Edit (new app: `make new-app`), then validate: `make lint` and `make dry-run` (server-side dry run through server1).
3. Get the user's OK to push if Flux paths are touched. Then commit with a clear message and the attribution trailer, and push.
4. Reconcile now: `ssh server1 'export KUBECONFIG=~/.kube/config; t=$(date +%s); kubectl -n flux-system annotate gitrepository flux-system reconcile.fluxcd.io/requestedAt=$t --overwrite; kubectl -n flux-system annotate kustomization apps reconcile.fluxcd.io/requestedAt=$t --overwrite'`.
5. Verify the specific resource and URL, then run `check-state.sh`.
6. Update the blueprint in a follow-up commit if it wasn't in the same one: `docs/architecture.md` tables and diagram, `inventory/homelab.env`, `docs/apps.md` for an added or removed app, `docs/decisions.md` for any choice, `docs/secrets.md` plus `K8S_SECRETS` in `backup-secrets.sh` for any new secret.

## 4. Secrets

- Never read secret values into the conversation. Listing names (`kubectl get secrets -A`) is fine, and so is listing keys with a go-template.
- New secret: give the user a `read -sp` one-liner to run themselves (pattern in `docs/secrets.md`), add a row to `docs/secrets.md`, and remind them to run `./scripts/backup-secrets.sh`.

## 5. After a power cut or reboot

`last -x reboot shutdown | head` on both servers (a reboot with no shutdown = power loss), then `check-state.sh`. Pods coming back can take about 3 min. If server1 is down, server2's pods keep running but nothing can be managed.

## 6. Rebuild

Follow `docs/rebuild.md` exactly. The user runs `setup-host.sh` with sudo. You can drive `bootstrap-cluster.sh` over SSH once the user has placed the decrypted bundle in `/dev/shm`. Afterwards, write a dated note in `docs/decisions.md` recording what didn't work as documented, and fix the runbook.
