#!/usr/bin/env bash
# Collect every secret needed to rebuild the homelab into ONE encrypted file.
# Run from your desktop (needs SSH aliases server1/server2 and gpg). You'll be asked
# for server1's sudo password once and for an encryption passphrase.
#
#   ./scripts/backup-secrets.sh [OUT_DIR]      (default: ~/homelab-backups)
#
# The output is NEVER committed (this repo is public). Keep a copy off the servers:
# password manager attachment, USB stick, or cloud drive. See docs/secrets.md.
set -euo pipefail
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${1:-$HOME/homelab-backups}"
KC='export KUBECONFIG=~/.kube/config;'
# namespace/name of every Secret that cannot be regenerated. Keep docs/secrets.md in sync.
K8S_SECRETS=(
  communication-hub/communication-hub-secrets
  communication-hub/ghcr-pull
  tailscale/operator-oauth
  csfloat-watch/csfloat-watch
  csfloat-watch/ghcr-pull
  davecs/ghcr-pull
  backup/restic
  backup/csgo-hub-db
  gatus/gatus
  flux-system/discord-webhook
  glitchtip/glitchtip
  beszel/beszel-agent
)

umask 077
STAGE="$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/homelab-secrets.XXXXXX")"
trap 'rm -rf "$STAGE"; ssh -o BatchMode=yes server1 "rm -rf ~/.homelab-secrets-stage" 2>/dev/null || true' EXIT
B="$STAGE/homelab-secrets"; mkdir -p "$B"/{k3s,flux,k8s,cloudflared/server1,cloudflared/server2,env}

echo "==> server1: root-owned files (sudo password prompt)"
ssh -t server1 'set -e; d=~/.homelab-secrets-stage; rm -rf $d; mkdir -m700 $d
  sudo cp /var/lib/rancher/k3s/server/token $d/k3s-token
  sudo sh -c "cp /etc/cloudflared/*.json $d/"
  sudo chown -R "$(id -u):$(id -g)" $d'
ssh -o BatchMode=yes server1 'cat ~/.homelab-secrets-stage/k3s-token' > "$B/k3s/token"
ssh -o BatchMode=yes server1 'cd ~/.homelab-secrets-stage && tar -cf - *.json' | tar -xf - -C "$B/cloudflared/server1"

echo "==> server1: Flux deploy key, env files"
for f in flux-homelab-deploy:identity flux-homelab-deploy.pub:identity.pub flux-github-known_hosts:known_hosts; do
  ssh -o BatchMode=yes server1 "cat ~/.ssh/${f%%:*}" > "$B/flux/${f##*:}"; done
ssh -o BatchMode=yes server1 'cat ~/homelab/docker/media-server/.env 2>/dev/null' > "$B/env/media-server.env" || true

echo "==> cluster Secrets"
for s in "${K8S_SECRETS[@]}"; do
  ns=${s%%/*}; n=${s##*/}
  if ssh -o BatchMode=yes server1 "$KC kubectl -n $ns get secret $n -o json" > "$STAGE/raw.json" 2>/dev/null; then
    python3 - "$STAGE/raw.json" > "$B/k8s/$ns--$n.json" <<'PY'
import json, sys
o = json.load(open(sys.argv[1])); m = o["metadata"]
o["metadata"] = {k: m[k] for k in ("name", "namespace", "labels") if k in m}
a = {k: v for k, v in m.get("annotations", {}).items() if "last-applied" not in k}
if a: o["metadata"]["annotations"] = a
json.dump(o, sys.stdout, indent=1)
PY
    echo "    $s"
  else echo "    MISSING: $s (not in cluster — skipped)"; fi
done

echo "==> server2: tunnel credentials, csgo-hub .env"
ssh -o BatchMode=yes server2 'cd ~/.cloudflared && tar -cf - *.json cert.pem' | tar -xf - -C "$B/cloudflared/server2"
ssh -o BatchMode=yes server2 'cat ~/csgo-hub/.env' > "$B/env/csgo-hub.env"

date -u +%FT%TZ > "$B/CREATED"; git -C "$REPO_DIR" rev-parse --short HEAD > "$B/REPO_COMMIT"
mkdir -p "$OUT_DIR"; OUT="$OUT_DIR/homelab-secrets-$(date +%Y%m%d).tar.gpg"
echo "==> encrypting (choose a strong passphrase and store it in your password manager)"
tar -C "$STAGE" -cf - homelab-secrets | gpg --symmetric --cipher-algo AES256 --pinentry-mode loopback -o "$OUT"
echo
echo "Wrote $OUT ($(du -h "$OUT" | cut -f1)). Contents:"
(cd "$B" && find . -type f | sort | sed 's/^/  /')
echo "Copy it somewhere that is NOT these servers. Restore: gpg -d FILE | tar -xf -"
