#!/usr/bin/env bash
set -euo pipefail

tailscale serve --bg http://127.0.0.1:3333
echo ""
tailscale serve status
