#!/bin/bash
# Fresh Hyprland clients and monitors snapshot for target brackets.
set -euo pipefail

clients=$(hyprctl -j clients)
monitors=$(hyprctl -j monitors)
jq -n --argjson clients "$clients" --argjson monitors "$monitors" \
  '{clients: $clients, monitors: $monitors}'
