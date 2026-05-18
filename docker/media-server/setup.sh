#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

MEDIA_PATH="$(cd ../.. && pwd)/media"
[[ -d "${MEDIA_PATH}" ]] || { echo "Missing: ${MEDIA_PATH}"; exit 1; }

touch .env
if grep -q '^MEDIA_PATH=' .env; then
  sed -i "s|^MEDIA_PATH=.*|MEDIA_PATH=${MEDIA_PATH}|" .env
else
  echo "MEDIA_PATH=${MEDIA_PATH}" >> .env
fi
export MEDIA_PATH

# shellcheck disable=SC1091
[[ -f .env ]] && source .env

docker compose up -d

fb() {
  docker compose run --rm --no-deps filebrowser \
    -d /database/filebrowser.db "$@"
}

if [[ -n "${ADMIN_PASSWORD:-}" || -n "${FRIEND_USER:-}" ]]; then
  echo "Applying users from .env..."
  docker compose stop filebrowser

  if [[ -n "${ADMIN_PASSWORD:-}" ]]; then
    fb users update admin --password "${ADMIN_PASSWORD}"
    echo "Admin password set."
  fi

  if [[ -n "${FRIEND_USER:-}" ]]; then
    [[ -n "${FRIEND_PASSWORD:-}" ]] || { echo "Set FRIEND_PASSWORD in .env"; exit 1; }
    perms=(--scope / --perm.download --perm.create --perm.delete --perm.modify --perm.rename)
    if fb users add "${FRIEND_USER}" "${FRIEND_PASSWORD}" "${perms[@]}" 2>/dev/null; then
      echo "Created user: ${FRIEND_USER}"
    else
      fb users update "${FRIEND_USER}" --password "${FRIEND_PASSWORD}" "${perms[@]}"
      echo "Updated user: ${FRIEND_USER}"
    fi
  fi

  docker compose up -d
fi

echo "Waiting for FileBrowser..."
for _ in $(seq 1 30); do
  curl -sf -o /dev/null "http://127.0.0.1:3333/" && break
  sleep 1
done

curl -sf -o /dev/null "http://127.0.0.1:3333/" || { echo "Not ready on port 3333"; exit 1; }

echo ""
echo "Ready: http://127.0.0.1:3333"
[[ -z "${ADMIN_PASSWORD:-}" ]] && echo "Admin: admin / admin"
[[ -n "${FRIEND_USER:-}" ]] && echo "Friend login: ${FRIEND_USER}"
ts_ip="$(tailscale ip -4 2>/dev/null || true)"
[[ -n "${ts_ip}" ]] && echo "Tailnet: http://${ts_ip}:3333"
