#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

# Repo media/ only — on your server this is /home/landon/homelab/media
MEDIA_PATH="$(cd ../.. && pwd)/media"

if [[ ! -d "${MEDIA_PATH}" ]]; then
  echo "Media directory does not exist: ${MEDIA_PATH}"
  echo "Create it in the repo: mkdir -p ${MEDIA_PATH}"
  exit 1
fi

# docker compose reads MEDIA_PATH from .env in this directory
touch .env
if grep -q '^MEDIA_PATH=' .env; then
  sed -i "s|^MEDIA_PATH=.*|MEDIA_PATH=${MEDIA_PATH}|" .env
else
  echo "MEDIA_PATH=${MEDIA_PATH}" >> .env
fi
export MEDIA_PATH
echo "Using media folder: ${MEDIA_PATH}"

if [[ -f .env ]]; then
  # shellcheck disable=SC1091
  source .env
fi

docker compose up -d

echo "Waiting for FileBrowser..."
for _ in $(seq 1 30); do
  if curl -sf -o /dev/null "http://127.0.0.1:3333/"; then
    break
  fi
  sleep 1
done

if ! curl -sf -o /dev/null "http://127.0.0.1:3333/"; then
  echo "FileBrowser did not become ready on http://127.0.0.1:3333"
  exit 1
fi

echo "FileBrowser is up at http://127.0.0.1:3333"

if [[ -n "${ADMIN_PASSWORD:-}" ]]; then
  docker compose exec -T filebrowser \
    filebrowser users update admin --password "${ADMIN_PASSWORD}"
  echo "Admin password updated."
else
  echo "Default login: admin / admin — change in the UI or set ADMIN_PASSWORD and re-run."
fi

if [[ -n "${FRIEND_USER:-}" && -n "${FRIEND_PASSWORD:-}" ]]; then
  friend_perms=(
    --scope /
    --perm.create --perm.delete --perm.download
    --perm.modify --perm.rename --perm.share
  )
  if ! docker compose exec -T filebrowser \
      filebrowser users add "${FRIEND_USER}" "${FRIEND_PASSWORD}" "${friend_perms[@]}" 2>/dev/null; then
    docker compose exec -T filebrowser \
      filebrowser users update "${FRIEND_USER}" --password "${FRIEND_PASSWORD}" "${friend_perms[@]}"
    echo "Updated friend user: ${FRIEND_USER}"
  else
    echo "Created friend user: ${FRIEND_USER}"
  fi
else
  echo "Set FRIEND_USER and FRIEND_PASSWORD in .env to create a friend account via CLI."
fi

echo ""
echo "Tailnet access (any device on your tailnet):"
if ts_ip="$(tailscale ip -4 2>/dev/null)"; then
  echo "  http://${ts_ip}:3333"
fi
echo "  http://$(hostname -s):3333  (if MagicDNS is enabled)"
echo ""
echo "Share FileBrowser login credentials with tailnet users."
