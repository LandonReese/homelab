#!/usr/bin/env bash
# Second stage of a rebuild: restore cluster secrets and hand control to Flux.
# Run on server1 as the admin user (NOT root), after `sudo ./hosts/setup-host.sh server1`.
#
#   ./scripts/bootstrap-cluster.sh SECRETS_DIR
#
# Everything under clusters/ infrastructure/ apps/ is then applied by Flux from GitHub.
set -euo pipefail
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$REPO_DIR/inventory/homelab.env"
S="${1:?usage: $0 SECRETS_DIR (decrypted homelab-secrets folder)}"
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}"
step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }

step "waiting for nodes"
kubectl wait --for=condition=Ready node --all --timeout=300s
kubectl get nodes -o wide

step "restoring Secrets"
for f in "$S"/k8s/*.json; do
  ns=$(basename "$f" | sed 's/--.*//')
  kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  kubectl apply -f "$f"
done
kubectl create namespace flux-system --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n flux-system create secret generic flux-system \
  --from-file=identity="$S/flux/identity" --from-file=identity.pub="$S/flux/identity.pub" \
  --from-file=known_hosts="$S/flux/known_hosts" --dry-run=client -o yaml | kubectl apply -f -

step "installing Flux + sync (from clusters/my-homelab/flux-system)"
kubectl apply -k "$REPO_DIR/clusters/my-homelab/flux-system"
kubectl -n flux-system wait --for=condition=Available deploy --all --timeout=300s
echo "waiting for Flux to apply infrastructure + apps (up to 10 min)..."
for k in flux-system infrastructure apps; do
  for i in $(seq 1 60); do kubectl -n flux-system get kustomization "$k" >/dev/null 2>&1 && break; sleep 10; done
  kubectl -n flux-system wait --for=condition=Ready kustomization "$k" --timeout=600s || echo "WARN: $k not Ready yet"
done

step "communication-hub (not managed by Flux yet — applied from its repo)"
CH="$HOME/$COMMHUB_REPO/deploy/k8s"
if [ -d "$CH" ]; then
  echo "NOTE: the repo pins frontend to :latest; the cluster ran a fixed tag before. See docs/decisions.md."
  kubectl apply -k "$CH"
else echo "SKIPPED: $CH missing (clone $GITHUB_OWNER/$COMMHUB_REPO first)"; fi

step "status"
flux get all -A 2>/dev/null | head -40 || kubectl -n flux-system get kustomizations,helmreleases
cat <<EOF

Next:
  - Restore DATA (not covered by this script): Postgres volumes, $MEDIA_PATH, $JELLYFIN_DATA.
  - From your desktop: ./scripts/check-state.sh
  - Logins: docs/rebuild.md "After the rebuild".
EOF
