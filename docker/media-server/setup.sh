#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

MEDIA_PATH=/homelab/media
REPO_MEDIA="$(cd ../.. && pwd)/media"

if [[ ! -d "${MEDIA_PATH}" ]]; then
  echo "Media directory does not exist: ${MEDIA_PATH}"
  echo ""
  if [[ -d "${REPO_MEDIA}" ]]; then
    echo "Your repo media folder exists at:"
    echo "  ${REPO_MEDIA}"
    echo ""
    echo "Point /homelab/media at it (pick one):"
    echo ""
    echo "  sudo mkdir -p /homelab"
    echo "  sudo ln -sfn ${REPO_MEDIA} ${MEDIA_PATH}"
    echo ""
    echo "Or copy files into a new directory:"
    echo ""
    echo "  sudo mkdir -p ${MEDIA_PATH}"
    echo "  sudo chown \$USER:\$USER ${MEDIA_PATH}"
    echo "  cp -a ${REPO_MEDIA}/. ${MEDIA_PATH}/"
  else
    echo "Create it and add your files:"
    echo ""
    echo "  sudo mkdir -p ${MEDIA_PATH}"
    echo "  sudo chown \$USER:\$USER ${MEDIA_PATH}"
  fi
  exit 1
fi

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
echo "Next: ./serve.sh  (expose on tailnet)"
echo "Then send your friend the serve URL and their FileBrowser credentials."
