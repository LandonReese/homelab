#!/usr/bin/env bash
# Lint the whole repo. Same checks run in pre-commit, `make lint` and GitHub Actions.
# Reads only the repo; touches nothing live.
#
#   ./scripts/lint.sh            # all checks
#   ./scripts/lint.sh yaml k8s   # only some: yaml k8s shell secrets docs apps
#
# Needs: yamllint kustomize kubeconform shellcheck gitleaks markdownlint-cli2
#   macOS:  brew install yamllint kustomize kubeconform shellcheck gitleaks markdownlint-cli2
# Exit code: 0 clean, 1 something failed (each failing check is listed at the end).
set -uo pipefail
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_DIR" || exit 1
# shellcheck source=../inventory/homelab.env
source inventory/homelab.env

# Kubernetes version to validate against: the minor version the cluster runs.
K8S_VERSION="$(sed -E 's/^v?([0-9]+\.[0-9]+).*/\1/' <<<"$K3S_VERSION").0"
# Flux and other CRD schemas, published as JSON by the community CRDs catalog.
CRD_SCHEMAS='https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json'
# Every Kustomization that Flux applies.
KUSTOMIZE_DIRS=(clusters/my-homelab infrastructure apps)

FAILED=()
hdr() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
need() { command -v "$1" >/dev/null || { echo "missing tool: $1 (see the top of scripts/lint.sh)"; return 1; }; }
run() { local name=$1; shift; hdr "$name"; if "$@"; then printf '\033[32mok\033[0m\n'; else FAILED+=("$name"); fi; }

lint_yaml() { need yamllint && yamllint --strict .; }

lint_k8s() {
  need kustomize && need kubeconform || return 1
  local d ok=0
  for d in "${KUSTOMIZE_DIRS[@]}"; do
    echo "-- $d (Kubernetes $K8S_VERSION)"
    kustomize build "$d" | kubeconform -strict -summary \
      -kubernetes-version "$K8S_VERSION" \
      -skip CustomResourceDefinition \
      -schema-location default -schema-location "$CRD_SCHEMAS" || ok=1
  done
  return $ok
}

lint_shell() {
  need shellcheck || return 1
  git ls-files -z '*.sh' | xargs -0 shellcheck -x -S warning
}

lint_secrets() {
  need gitleaks || return 1
  # Scans the working tree, including files not committed yet. Public repo: nothing secret may land.
  gitleaks dir --no-banner --redact .
}

lint_docs() {
  need markdownlint-cli2 || return 1
  markdownlint-cli2
}

# Every app folder must be wired up: listed in apps/kustomization.yaml (or
# deliberately commented out there) and documented in docs/apps.md.
lint_apps() {
  local d name ok=0
  for d in apps/*/; do
    name=$(basename "$d")
    [ -f "$d/kustomization.yaml" ] || { echo "apps/$name: no kustomization.yaml"; ok=1; }
    grep -qE "^\s*#?\s*-\s+$name\s*$" apps/kustomization.yaml \
      || { echo "apps/$name: not listed in apps/kustomization.yaml"; ok=1; }
    grep -qE "\[\`?$name\`?\]|\`apps/$name\`|^\| \*\*$name\*\*" docs/apps.md \
      || { echo "apps/$name: no row in docs/apps.md"; ok=1; }
  done
  return $ok
}

checks=("$@"); [ ${#checks[@]} -eq 0 ] && checks=(yaml k8s shell secrets docs apps)
for c in "${checks[@]}"; do
  case $c in
    yaml) run "YAML (yamllint)" lint_yaml ;;
    k8s) run "Kubernetes manifests (kustomize + kubeconform)" lint_k8s ;;
    shell) run "Shell scripts (shellcheck)" lint_shell ;;
    secrets) run "Secrets (gitleaks)" lint_secrets ;;
    docs) run "Markdown (markdownlint)" lint_docs ;;
    apps) run "App wiring (apps/ ↔ kustomization ↔ docs/apps.md)" lint_apps ;;
    *) echo "unknown check: $c (yaml k8s shell secrets docs apps)"; exit 2 ;;
  esac
done

if [ ${#FAILED[@]} -gt 0 ]; then
  printf '\n\033[31mFAILED:\033[0m %s\n' "${FAILED[*]}"; exit 1
fi
printf '\n\033[32mAll checks passed.\033[0m\n'
