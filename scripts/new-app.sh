#!/usr/bin/env bash
# Scaffold a new app: apps/<name>/ with Namespace, Deployment, Service and a
# Tailscale Ingress (https://<name>.<tailnet>), wired into apps/kustomization.yaml
# and docs/apps.md. Only writes files in this repo; nothing is deployed until you push.
#
#   ./scripts/new-app.sh <name> <image:tag> <port>
#   make new-app NAME=whoami IMAGE=traefik/whoami:v1.11.0 PORT=80
set -euo pipefail
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_DIR"
# shellcheck source=../inventory/homelab.env
source inventory/homelab.env

usage() { echo "usage: $0 <name> <image:tag> <port>"; exit 2; }
[ $# -eq 3 ] || usage
NAME=$1 IMAGE=$2 PORT=$3

[[ $NAME =~ ^[a-z][a-z0-9-]{0,30}[a-z0-9]$ ]] || { echo "name must be lowercase letters, digits and dashes (DNS label)"; exit 2; }
[[ $PORT =~ ^[0-9]+$ ]] && [ "$PORT" -ge 1 ] && [ "$PORT" -le 65535 ] || { echo "port must be 1-65535"; exit 2; }
# Rule 4 in CLAUDE.md: pinned versions only.
tag=${IMAGE##*:}
if [[ $IMAGE != *:* || $tag == */* || $tag == latest ]]; then
  echo "image must have a pinned tag, e.g. traefik/whoami:v1.11.0 (no :latest)"; exit 2
fi
[ -e "apps/$NAME" ] && { echo "apps/$NAME already exists"; exit 1; }

TAILNET=$(grep -oE '[a-z0-9-]+\.ts\.net' docs/architecture.md | head -1)
mkdir -p "apps/$NAME"

cat > "apps/$NAME/kustomization.yaml" <<EOF
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - $NAME.yaml
EOF

cat > "apps/$NAME/$NAME.yaml" <<EOF
# $NAME: TODO one line on what it does, plus its homepage URL.
# https://$NAME.$TAILNET (tailnet only)
apiVersion: v1
kind: Namespace
metadata:
  name: $NAME
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: $NAME
  namespace: $NAME
  labels:
    app.kubernetes.io/name: $NAME
spec:
  replicas: 1
  selector:
    matchLabels:
      app.kubernetes.io/name: $NAME
  template:
    metadata:
      labels:
        app.kubernetes.io/name: $NAME
    spec:
      # Pin to a node if it needs local data or should survive server1 going down:
      # nodeSelector:
      #   kubernetes.io/hostname: $SERVER2_HOSTNAME
      containers:
        - name: $NAME
          image: $IMAGE
          ports:
            - name: http
              containerPort: $PORT
          # readinessProbe:
          #   httpGet: { path: /, port: http }
          resources:
            requests: { cpu: 10m, memory: 64Mi }
            limits: { memory: 256Mi }
---
apiVersion: v1
kind: Service
metadata:
  name: $NAME
  namespace: $NAME
spec:
  selector:
    app.kubernetes.io/name: $NAME
  ports:
    - name: http
      port: $PORT
      targetPort: http
---
# https://$NAME.$TAILNET
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: $NAME
  namespace: $NAME
spec:
  ingressClassName: tailscale
  defaultBackend:
    service:
      name: $NAME
      port:
        number: $PORT
  tls:
    - hosts: [$NAME]
EOF

# List it in apps/kustomization.yaml, after the last active entry.
last=$(grep -nE '^  - [a-z0-9-]+\s*$' apps/kustomization.yaml | tail -1 | cut -d: -f1)
sed -i.bak "${last}a\\
  - $NAME
" apps/kustomization.yaml && rm apps/kustomization.yaml.bak

# Add a catalog row before the disabled sample-secret row (or at the end of the table).
row="| [$NAME](../apps/$NAME/) | TODO | \`$NAME\` | | \`${IMAGE%:*}\` | none |"
before=$(grep -nE '^\| \[sample-secret\]' docs/apps.md | cut -d: -f1 || true)
after=$(grep -nE '^\| \[' docs/apps.md | tail -1 | cut -d: -f1)
awk -v r="$row" -v b="${before:-0}" -v a="$after" \
  'NR==b {print r} {print} NR==a && b==0 {print r}' docs/apps.md > docs/apps.md.tmp
mv docs/apps.md.tmp docs/apps.md
Title=$(printf '%s' "${NAME:0:1}" | tr '[:lower:]' '[:upper:]')${NAME:1}

cat <<EOF
Created apps/$NAME/ and wired it into apps/kustomization.yaml and docs/apps.md.

Next:
  1. Edit apps/$NAME/$NAME.yaml (resources, env, volumes, node) and the TODOs in docs/apps.md.
  2. Homepage card: add under "Tools" in apps/homepage/homepage.yaml, bump homelab/config-rev:
        - $Title:
            href: https://$NAME.$TAILNET
            description: TODO
  3. make lint && make dry-run
  4. Open a PR; Flux deploys after it merges to main.
EOF
