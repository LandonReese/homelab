#!/usr/bin/env bash
set -euo pipefail

ts_ip="$(tailscale ip -4 2>/dev/null)" || { echo "tailscale not running"; exit 1; }

echo "Share this URL with anyone on your tailnet:"
echo "  http://${ts_ip}:3333"
echo "  http://$(hostname -s):3333"
