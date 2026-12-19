#!/bin/bash
# Gather a fresh Overview snapshot from Hyprland and user processes.
set -euo pipefail

clients=$(hyprctl -j clients)
workspaces=$(hyprctl -j workspaces)
monitors=$(hyprctl -j monitors)
psmap=$(ps -eo pid=,pcpu=,rss= | jq -Rn '
  [inputs | split(" ") | map(select(length > 0)) | select(length >= 3)
   | {(.[0]): {cpu: (.[1] | tonumber), rss: (.[2] | tonumber)}}] | add // {}')

jq -n \
  --argjson clients "$clients" \
  --argjson workspaces "$workspaces" \
  --argjson monitors "$monitors" \
  --argjson ps "$psmap" \
  '{clients: $clients, workspaces: $workspaces, monitors: $monitors, ps: $ps}'
