#!/usr/bin/env bash
# Read-only health + drift check: compares the live homelab with this repo's blueprint.
# Run from your desktop (SSH aliases server1/server2, on the tailnet). Changes nothing.
#
#   ./scripts/check-state.sh          # human output
#   ./scripts/check-state.sh --quiet  # only WARN/FAIL lines + summary
#
# Exit code: 0 all pass, 1 warnings, 2 failures. Used by the AI helper (CLAUDE.md).
set -uo pipefail
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$REPO_DIR/inventory/homelab.env"
QUIET=no; [ "${1:-}" = --quiet ] && QUIET=yes
P=0 W=0 F=0 CUR=""
tag() { [ $QUIET = yes ] && printf '[%s] ' "$CUR"; }
pass() { P=$((P+1)); [ $QUIET = yes ] || printf '  \033[32mPASS\033[0m %s\n' "$*"; }
warn() { W=$((W+1)); printf '  \033[33mWARN\033[0m %s%s\n' "$(tag)" "$*"; }
fail() { F=$((F+1)); printf '  \033[31mFAIL\033[0m %s%s\n' "$(tag)" "$*"; }
sec()  { CUR="${1%% *}"; [ $QUIET = yes ] || printf '\n\033[1m%s\033[0m\n' "$*"; }
r() { ssh -o BatchMode=yes -o ConnectTimeout=8 "$1" "${@:2}" 2>/dev/null; }
k() { r server1 "export KUBECONFIG=~/.kube/config; $*"; }

for h in server1 server2; do
  up=$(echo $h | tr a-z A-Z); want_ip=$(eval echo "\$${up}_IP"); want_name=$(eval echo "\$${up}_HOSTNAME")
  role=$(eval echo "\$${up}_ROLE"); sep=$(eval echo "\$${up}_HOME_SEPARATE_DISK")
  sec "$h ($want_name, $want_ip, $role)"
  if ! r $h true; then fail "$h unreachable over SSH"; continue; fi
  [ "$(r $h uname -n)" = "$want_name" ] && pass "hostname" || fail "hostname is $(r $h uname -n), want $want_name"
  grep -q " $want_ip/" <<<"$(r $h "ip -4 -br addr")" && pass "LAN IP $want_ip" || fail "LAN IP $want_ip not configured"
  units="sshd NetworkManager NetworkManager-wait-online docker tailscaled cloudflared systemd-timesyncd"
  [ $role = server ] && units="$units k3s" || units="$units k3s-agent"
  [ $h = server1 ] && units="$units jellyfin media-uploader"
  for u in $units; do
    st=$(r $h "echo \$(systemctl is-enabled $u 2>/dev/null)/\$(systemctl is-active $u 2>/dev/null)")
    [ "$st" = enabled/active ] && pass "$u enabled+active" || fail "$u is $st (want enabled/active)"
  done
  failed=$(r $h "systemctl --failed --no-legend --plain | awk '{print \$1}' | tr '\n' ' '")
  [ -z "${failed// }" ] && pass "no failed units" || warn "failed units: $failed"
  ts=$(r $h "tailscale status --self --peers=false 2>&1")
  grep -q "$want_name" <<<"$ts" && pass "tailscale logged in" || fail "tailscale: $(echo "$ts" | head -1)"
  grep -q "client version" <<<"$ts" && warn "tailscaled not restarted after upgrade ($(echo "$ts" | grep -o '"[0-9.]*"' | tr '\n' ' '))"
  for m in / /home; do
    use=$(r $h "df --output=pcent $m | tail -1 | tr -dc 0-9")
    if [ -z "$use" ]; then warn "$m: no df"; elif [ "$use" -ge 85 ]; then fail "$m ${use}% full (k8s evicts pods ~85-90%)"
    elif [ "$use" -ge 70 ]; then warn "$m ${use}% full"; else pass "$m ${use}% used"; fi
  done
  if [ "$sep" = yes ]; then
    grep -q nofail <<<"$(r $h "grep -E '^[^#].*\s/home\s' /etc/fstab")" && pass "/home has nofail" \
      || warn "/home (separate disk) lacks nofail: a dead disk blocks boot (fix: setup-host.sh)"
  fi
  [ "$(r $h uname -r)" = "$(r $h "ls /usr/lib/modules | sort -V | tail -1")" ] && pass "running kernel = installed" \
    || warn "kernel updated but not rebooted (modules mismatch)"
done

sec "cluster"
nodes=$(k "kubectl get nodes --no-headers")
for n in $SERVER1_HOSTNAME $SERVER2_HOSTNAME; do
  grep -q "^$n .*Ready" <<<"$nodes" && pass "node $n Ready" || fail "node $n not Ready"
done
grep -q "$K3S_VERSION" <<<"$nodes" && pass "k3s $K3S_VERSION" || warn "k3s version differs from inventory ($K3S_VERSION)"
while read -r kind name ready msg; do
  [ -z "$kind" ] && continue
  [ "$ready" = True ] && pass "flux $kind/$name" || fail "flux $kind/$name: $msg"
done < <(k "kubectl get gitrepositories,kustomizations,helmreleases -A -o jsonpath='{range .items[*]}{.kind} {.metadata.name} {.status.conditions[?(@.type==\"Ready\")].status} {.status.conditions[?(@.type==\"Ready\")].message}{\"\n\"}{end}'" | cut -c1-200)
bad=$(k "kubectl get pods -A --no-headers | grep -vE 'Running|Completed'" | awk '{print $1"/"$2"("$4")"}')
bad_unknown=$(echo "$bad" | grep -v '^csgo-hub/' | tr '\n' ' ')
[ -z "${bad_unknown// }" ] && pass "all pods healthy (except known csgo-hub)" || fail "unhealthy pods: $bad_unknown"
notready=$(k "kubectl get pods -A --no-headers" | awk '$3 ~ /^0\// && $4=="Running" {print $1"/"$2}' | tr '\n' ' ')
[ -z "${notready// }" ] && pass "no running-but-unready pods" || warn "running but not ready: $notready"

sec "endpoints"
chk() { code=$(curl -s -o /dev/null -m 15 -w '%{http_code}' "$1"); case $code in 2??|3??) pass "$1 -> $code";; *) fail "$1 -> $code";; esac; }
for h in $SERVER1_TUNNEL_HOSTNAMES $SERVER2_TUNNEL_HOSTNAMES; do chk "https://$h/"; done
for h in home cluster files csfloat-watch status beszel glitchtip; do chk "https://$h.$TAILNET/"; done
chk "http://$SERVER1_IP:8095/"; chk "http://$SERVER1_IP:8096/"

sec "backups"
while read -r name last; do
  [ -z "$name" ] && continue
  if [ -z "$last" ]; then warn "backup/$name has not completed yet"; continue; fi
  # BSD date (macOS) first, then GNU date (Linux)
  ts=$(date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$last" +%s 2>/dev/null || date -d "$last" +%s)
  age=$(( ($(date +%s) - ts) / 3600 ))
  [ $age -le 26 ] && pass "backup/$name last success ${age}h ago" || fail "backup/$name last success ${age}h ago (want <= 26h)"
done < <(k "kubectl -n backup get cronjob backup-server1 backup-server2 -o jsonpath='{range .items[*]}{.metadata.name} {.status.lastSuccessfulTime}{\"\\n\"}{end}'")

sec "repo"
git -C "$REPO_DIR" fetch -q 2>/dev/null
live=$(k "kubectl -n flux-system get gitrepository flux-system -o jsonpath='{.status.artifact.revision}'" | sed 's/.*://')
head=$(git -C "$REPO_DIR" rev-parse origin/main 2>/dev/null)
[ "$live" = "$head" ] && pass "Flux is at origin/main (${head:0:7})" || warn "Flux at ${live:0:7}, origin/main is ${head:0:7} (sync pending?)"
[ -z "$(git -C "$REPO_DIR" status --porcelain)" ] && pass "local repo clean" || warn "local repo has uncommitted changes"

printf '\n\033[1mSummary:\033[0m %d pass, %d warn, %d fail\n' $P $W $F
[ $F -gt 0 ] && exit 2; [ $W -gt 0 ] && exit 1; exit 0
