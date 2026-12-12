#!/usr/bin/env bash
# Create the Secrets for backups, Gatus, Flux alerts and GlitchTip (and, with --beszel, the
# Beszel agents). Run from your desktop AFTER Flux has created the namespaces.
# Values are generated or prompted for and piped straight into the cluster: nothing is
# printed or written to disk. Existing Secrets are left alone (never regenerates the
# restic password: that would orphan the existing backups).
#
#   ./scripts/create-ops-secrets.sh            # backup, gatus, flux alerts, glitchtip
#   ./scripts/create-ops-secrets.sh --beszel   # beszel/beszel-agent (KEY + TOKEN from the hub UI)
#   ./scripts/create-ops-secrets.sh --discord  # add or replace the Discord webhook (Gatus + Flux alerts)
#
# Discord is optional: press Enter at the webhook prompt to skip it. Gatus still checks
# everything and records backup heartbeats; it just doesn't alert.
#
# Afterwards: ./scripts/backup-secrets.sh, because the restic password only lives in the cluster
# and in that bundle.
set -euo pipefail
K='export KUBECONFIG=~/.kube/config;'
kc() { ssh -o BatchMode=yes server1 "$K kubectl $*"; }
exists() { kc -n "$1" get secret "$2" >/dev/null 2>&1; }
# usage: printf 'KEY=value\n...' | mk NAMESPACE NAME
mk() { ssh -o BatchMode=yes server1 "$K kubectl -n $1 create secret generic $2 --from-env-file=/dev/stdin --dry-run=client -o yaml | kubectl apply -f - >/dev/null" && echo "  created $1/$2"; }
rand() { openssl rand -hex 32; }
need_ns() { kc get ns "$1" >/dev/null 2>&1 || { echo "namespace $1 missing: push the manifests and let Flux reconcile first"; exit 1; }; }

if [ "${1:-}" = --beszel ]; then
  need_ns beszel
  echo "From https://beszel.tail2d1c89.ts.net: Settings -> Tokens (universal token), and the public key under Add system."
  read -rsp "Beszel public KEY (ssh-ed25519 ...): " KEY; echo
  read -rsp "Beszel universal TOKEN: " TOKEN; echo
  printf 'KEY=%s\nTOKEN=%s\n' "$KEY" "$TOKEN" | ssh -o BatchMode=yes server1 "$K kubectl -n beszel create secret generic beszel-agent --from-env-file=/dev/stdin --dry-run=client -o yaml | kubectl apply -f - >/dev/null" \
    && echo "  set beszel/beszel-agent"
  kc -n beszel rollout restart ds/beszel-agent >/dev/null && echo "  restarted the agents"
  exit 0
fi

WEBHOOK="" ASKED=no
# usage: ask_webhook [required]. Empty answer = no Discord alerts (unless required).
ask_webhook() {
  [ $ASKED = yes ] && return; ASKED=yes
  read -rsp "Discord webhook URL for the alerts channel (Channel -> Integrations -> Webhooks; Enter = no Discord for now): " WEBHOOK; echo
  if [ -z "$WEBHOOK" ] && [ "${1:-}" != required ]; then
    echo "  no Discord: alerts are off. Add one later with: $0 --discord"; return
  fi
  case $WEBHOOK in https://discord.com/api/webhooks/*|https://discordapp.com/api/webhooks/*) ;; *) echo "that is not a Discord webhook URL"; exit 1;; esac
}

if [ "${1:-}" = --discord ]; then
  # Add or replace the Discord webhook for Gatus and Flux alerts. Keeps Gatus's heartbeat token.
  need_ns gatus; need_ns flux-system
  ask_webhook required
  TOKEN=$(kc -n backup get secret restic -o "jsonpath={.data.GATUS_TOKEN}" | base64 -d)
  printf 'DISCORD_WEBHOOK_URL=%s\nHEARTBEAT_TOKEN=%s\n' "$WEBHOOK" "$TOKEN" | mk gatus gatus
  printf 'address=%s\n' "$WEBHOOK" | mk flux-system discord-webhook
  unset TOKEN WEBHOOK
  kc -n gatus rollout restart deploy/gatus >/dev/null && echo "  restarted Gatus to load the webhook"
  echo "Next: ./scripts/backup-secrets.sh"
  exit 0
fi

for ns in backup gatus glitchtip flux-system; do need_ns $ns; done

echo "==> backup/restic"
if exists backup restic; then echo "  exists, kept"
else printf 'RESTIC_PASSWORD=%s\nGATUS_TOKEN=%s\n' "$(rand)" "$(rand)" | mk backup restic; fi

echo "==> gatus/gatus"
if exists gatus gatus; then echo "  exists, kept"
else
  ask_webhook
  # the heartbeat token must match the one the backup jobs send
  TOKEN=$(kc -n backup get secret restic -o "jsonpath={.data.GATUS_TOKEN}" | base64 -d)
  printf 'DISCORD_WEBHOOK_URL=%s\nHEARTBEAT_TOKEN=%s\n' "$WEBHOOK" "$TOKEN" | mk gatus gatus
  unset TOKEN
fi

echo "==> flux-system/discord-webhook"
if exists flux-system discord-webhook; then echo "  exists, kept"
else
  ask_webhook
  if [ -n "$WEBHOOK" ]; then printf 'address=%s\n' "$WEBHOOK" | mk flux-system discord-webhook
  else echo "  skipped (no Discord): Flux won't send alerts"; fi
fi

echo "==> backup/csgo-hub-db (password copied from server2 ~/csgo-hub/.env)"
if exists backup csgo-hub-db; then echo "  exists, kept"
else ssh -o BatchMode=yes server2 'grep "^POSTGRES_PASSWORD=" ~/csgo-hub/.env | head -1 | sed "s/^POSTGRES_PASSWORD=/PGPASSWORD=/"' | mk backup csgo-hub-db; fi

echo "==> glitchtip/glitchtip"
if exists glitchtip glitchtip; then echo "  exists, kept"
else
  PW=$(rand)
  printf 'SECRET_KEY=%s\nPOSTGRES_PASSWORD=%s\nDATABASE_URL=postgres://glitchtip:%s@glitchtip-postgres:5432/glitchtip\n' "$(rand)" "$PW" "$PW" | mk glitchtip glitchtip
  unset PW
fi
unset WEBHOOK

echo
echo "Done. Pods waiting on these Secrets start on their own within a minute or two."
echo "Next: ./scripts/backup-secrets.sh  (the restic password exists nowhere else)"
