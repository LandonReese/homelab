#!/bin/sh
set -e

# When run via `docker compose`, env comes from compose. When run manually, load .env.
if [ -z "${USERNAME:-}" ] || [ -z "${PASSWORD:-}" ]; then
  env_file="$(dirname "$0")/.env"
  if [ -f "$env_file" ]; then
    set -a
    # shellcheck disable=SC1090
    . "$env_file"
    set +a
  fi
fi

DB=/database/filebrowser.db

: "${USERNAME:?Set USERNAME in .env}"
: "${PASSWORD:?Set PASSWORD in .env}"

if [ "${#PASSWORD}" -lt 12 ]; then
  echo "PASSWORD must be at least 12 characters (FileBrowser requirement)" >&2
  exit 1
fi

fb() {
  filebrowser -d "$DB" "$@"
}

if [ ! -f "$DB" ]; then
  fb config init -r /srv
fi

if fb users update "$USERNAME" -p "$PASSWORD" 2>/dev/null; then
  :
elif fb users update admin -u "$USERNAME" -p "$PASSWORD"; then
  :
else
  fb users add "$USERNAME" "$PASSWORD" --perm.admin --scope /
fi

exec filebrowser
