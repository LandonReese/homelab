#!/usr/bin/env bash
# Rebuild one homelab host from a fresh Arch install. Idempotent: safe to re-run.
#
#   sudo ./hosts/setup-host.sh <server1|server2> [SECRETS_DIR] [--apply-network]
#
# SECRETS_DIR is the decrypted bundle from scripts/backup-secrets.sh (see docs/rebuild.md).
# Without it, steps that need secrets are skipped and listed at the end.
# --apply-network switches the NIC to the static IP from the inventory. Leave it off
# when you're connected over SSH to a different address — the session will drop.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../inventory/homelab.env
source "$REPO_DIR/inventory/homelab.env"
T="$REPO_DIR/hosts/templates"

HOST_KEY="${1:-}"; SECRETS="${2:-}"; APPLY_NET=no
for a in "$@"; do [ "$a" = --apply-network ] && APPLY_NET=yes; done
[ "$SECRETS" = --apply-network ] && SECRETS=""
case "$HOST_KEY" in server1|server2) ;; *) echo "usage: sudo $0 <server1|server2> [SECRETS_DIR] [--apply-network]"; exit 2;; esac
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }

up=$(echo "$HOST_KEY" | tr '[:lower:]' '[:upper:]')
HOSTNAME_WANT=$(eval echo "\$${up}_HOSTNAME"); IP=$(eval echo "\$${up}_IP")
ROLE=$(eval echo "\$${up}_ROLE");             SEP_HOME=$(eval echo "\$${up}_HOME_SEPARATE_DISK")
U=$ADMIN_USER; UHOME=$(getent passwd "$U" | cut -d: -f6)
[ -n "$UHOME" ] || { echo "user $U must exist first (see docs/rebuild.md step 1)"; exit 1; }

TODO=()
step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
skip() { printf '    skipped: %s\n' "$*"; TODO+=("$*"); }
need_secret() { [ -n "$SECRETS" ] && [ -e "$SECRETS/$1" ]; }
as_user() { sudo -u "$U" -H "$@"; }

step "hostname, timezone"
hostnamectl set-hostname "$HOSTNAME_WANT"
timedatectl set-timezone "$TIMEZONE"; timedatectl set-ntp true

step "packages"
mapfile -t PKGS < <(cat "$REPO_DIR/hosts/packages/common.txt" "$REPO_DIR/hosts/packages/$HOST_KEY.txt" | grep -v '^\s*$')
pacman -Syu --needed --noconfirm "${PKGS[@]}"

step "zram swap, sysctl"
install -m644 "$T/zram-generator.conf" /etc/systemd/zram-generator.conf
install -m644 "$T/99-k3s.conf" /etc/sysctl.d/99-k3s.conf; sysctl -q --system

step "base services"
usermod -aG docker "$U"
systemctl enable --now sshd NetworkManager NetworkManager-wait-online systemd-timesyncd fstrim.timer docker tailscaled

step "/home mount resilience"
if [ "$SEP_HOME" = yes ] && grep -qE '^[^#].*\s/home\s' /etc/fstab; then
  if grep -q nofail <<<"$(grep -E '^[^#].*\s/home\s' /etc/fstab)"; then echo "    /home already nofail"
  else
    cp -a /etc/fstab "/etc/fstab.bak-$(date +%s)"
    # 4th field = options. nofail: a dead /home disk must not stop the cluster from booting.
    awk '!/^#/ && $2=="/home" && $4 !~ /nofail/ {$4=$4",nofail,x-systemd.device-timeout=30s"} {print}' OFS='\t' /etc/fstab > /etc/fstab.new
    mv /etc/fstab.new /etc/fstab; systemctl daemon-reload; echo "    added nofail to /home"
  fi
fi

step "static IP $IP/$LAN_CIDR_PREFIX"
DEV=$(nmcli -t -f DEVICE,TYPE dev | awk -F: '$2=="ethernet"{print $1; exit}')
CON=$(nmcli -t -f NAME,DEVICE con show | awk -F: -v d="$DEV" '$2==d{print $1; exit}')
CUR=$(nmcli -g ipv4.addresses con show "$CON" 2>/dev/null || true)
if [ "$CUR" = "$IP/$LAN_CIDR_PREFIX" ]; then echo "    $CON ($DEV) already $CUR"
elif [ "$APPLY_NET" = yes ]; then
  nmcli con mod "$CON" ipv4.method manual ipv4.addresses "$IP/$LAN_CIDR_PREFIX" ipv4.gateway "$LAN_GATEWAY" ipv4.dns "$LAN_DNS" connection.autoconnect yes
  nmcli con up "$CON"
else skip "static IP not applied (currently '${CUR:-dhcp}'); re-run with --apply-network from the console"; fi

step "k3s $K3S_VERSION ($ROLE)"
install -d /etc/rancher/k3s
install -m644 "$T/k3s-resolv.conf" /etc/rancher/k3s/resolv.conf
if [ "$ROLE" = server ]; then
  install -m644 "$T/k3s-server-config.yaml" /etc/rancher/k3s/config.yaml
  if ! systemctl is-active -q k3s; then
    tok=(); need_secret k3s/token && tok=(K3S_TOKEN="$(cat "$SECRETS/k3s/token")")
    curl -sfL https://get.k3s.io | env INSTALL_K3S_VERSION="$K3S_VERSION" "${tok[@]}" sh -s - server
  else echo "    k3s already running ($(k3s --version | head -1))"; fi
  install -d -o "$U" -g "$U" "$UHOME/.kube"
  install -m600 -o "$U" -g "$U" /etc/rancher/k3s/k3s.yaml "$UHOME/.kube/config"
  step "flux CLI $FLUX_VERSION"
  if ! command -v flux >/dev/null || ! grep -q "$FLUX_VERSION" <<<"$(flux --version 2>/dev/null)"; then
    curl -sfL "https://github.com/fluxcd/flux2/releases/download/v$FLUX_VERSION/flux_${FLUX_VERSION}_linux_amd64.tar.gz" | tar -xz -C /usr/local/bin flux
  fi; flux --version
else
  if systemctl is-active -q k3s-agent; then echo "    k3s-agent already running"
  elif need_secret k3s/token; then
    curl -sfL https://get.k3s.io | env INSTALL_K3S_VERSION="$K3S_VERSION" K3S_URL="https://$SERVER1_IP:6443" \
      K3S_TOKEN="$(cat "$SECRETS/k3s/token")" sh -s - agent
  else skip "k3s agent not installed: needs SECRETS_DIR/k3s/token"; fi
fi

step "tailscale"
if tailscale status >/dev/null 2>&1; then echo "    already logged in"
else
  echo "    open the login URL below (servers keep MagicDNS off and SNAT off)"
  tailscale up --hostname="$HOSTNAME_WANT" --accept-dns=false --snat-subnet-routes=false
fi

write_tunnel_config() { # $1 out file, $2 tunnel id, $3 credentials path, $4 hostnames, $5 service url
  { echo "# Rendered by hosts/setup-host.sh from inventory/homelab.env. Do not edit on the host."
    echo "tunnel: $2"; echo "credentials-file: $3"; echo; echo "ingress:"
    for h in $4; do printf '  - hostname: %s\n    service: %s\n' "$h" "$5"; done
    echo "  - service: http_status:404"; } > "$1"; }

step "cloudflared"
if [ "$HOST_KEY" = server1 ]; then
  if need_secret cloudflared/server1; then
    json=$(ls "$SECRETS"/cloudflared/server1/*.json | head -1); id=$(basename "$json" .json)
    install -d -m755 /etc/cloudflared; install -m400 "$json" "/etc/cloudflared/$id.json"
    write_tunnel_config /etc/cloudflared/config.yml "$id" "/etc/cloudflared/$id.json" "$SERVER1_TUNNEL_HOSTNAMES" "http://$SERVER1_IP:80"
    install -m644 "$T/cloudflared-server1.service" /etc/systemd/system/cloudflared.service
    systemctl daemon-reload; systemctl enable cloudflared; systemctl restart cloudflared
  else skip "cloudflared (davecs.com): needs SECRETS_DIR/cloudflared/server1/<id>.json"; fi
else
  if need_secret cloudflared/server2; then
    CF="$UHOME/.cloudflared"; install -d -m700 -o "$U" -g "$U" "$CF"
    json=$(ls "$SECRETS"/cloudflared/server2/*.json | head -1); id=$(basename "$json" .json)
    install -m600 -o "$U" -g "$U" "$json" "$CF/$id.json"
    [ -f "$SECRETS/cloudflared/server2/cert.pem" ] && install -m600 -o "$U" -g "$U" "$SECRETS/cloudflared/server2/cert.pem" "$CF/cert.pem"
    write_tunnel_config "$CF/config.yml" "$id" "$CF/$id.json" "$SERVER2_TUNNEL_HOSTNAMES" "http://localhost:80"; chown "$U:$U" "$CF/config.yml"
    sed -e "s/@ADMIN_USER@/$U/g" -e "s/@TUNNEL_NAME@/$SERVER2_TUNNEL_NAME/g" "$T/cloudflared-server2.service" > /etc/systemd/system/cloudflared.service
    systemctl daemon-reload; systemctl enable cloudflared
  else skip "cloudflared (csgo-hub.com): needs SECRETS_DIR/cloudflared/server2/"; fi
fi

clone() { # $1 repo, $2 dest — private repos need the admin user's GitHub SSH key / gh login
  [ -d "$2/.git" ] && { as_user git -C "$2" pull -q --ff-only || true; return; }
  as_user git clone -q "git@github.com:$GITHUB_OWNER/$1.git" "$2" || { skip "clone $1 failed (is $U's SSH key on GitHub?)"; return 1; }; }

if [ "$HOST_KEY" = server1 ]; then
  step "jellyfin"; systemctl enable --now jellyfin
  step "media uploader (LandonServer :8095)"
  if clone "$LANDONSERVER_REPO" "$UHOME/$LANDONSERVER_REPO"; then
    (cd "$UHOME/$LANDONSERVER_REPO" && SUDO_USER="$U" ./deploy/install.sh)
  fi
  step "app repo checkouts"
  clone "$COMMHUB_REPO" "$UHOME/$COMMHUB_REPO" || true
  [ -d "$UHOME/homelab/.git" ] || as_user git clone -q "https://github.com/$GITHUB_OWNER/$HOMELAB_REPO.git" "$UHOME/homelab"
  install -d -o "$U" -g "$U" "$MEDIA_PATH"
  if need_secret env/media-server.env; then
    install -m600 -o "$U" -g "$U" "$SECRETS/env/media-server.env" "$UHOME/homelab/docker/media-server/.env"
  else skip "legacy docker filebrowser .env (optional)"; fi
else
  step "csgo-hub (docker compose)"
  if clone "$CSGOHUB_REPO" "$UHOME/$CSGOHUB_REPO"; then
    if need_secret env/csgo-hub.env; then
      install -m600 -o "$U" -g "$U" "$SECRETS/env/csgo-hub.env" "$UHOME/$CSGOHUB_REPO/.env"
      (cd "$UHOME/$CSGOHUB_REPO" && docker compose up -d --build)
      systemctl restart cloudflared || true
    else skip "csgo-hub not started: needs SECRETS_DIR/env/csgo-hub.env"; fi
  fi
fi

step "done: $HOSTNAME_WANT ($ROLE)"
if [ ${#TODO[@]} -gt 0 ]; then echo "Still to do:"; printf '  - %s\n' "${TODO[@]}"; fi
[ "$ROLE" = server ] && echo "Next: as $U, run ./scripts/bootstrap-cluster.sh ${SECRETS:-<SECRETS_DIR>}"
echo "Then from your desktop: ./scripts/check-state.sh"
