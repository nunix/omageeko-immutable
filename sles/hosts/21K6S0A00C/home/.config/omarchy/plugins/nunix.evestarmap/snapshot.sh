#!/bin/bash
# Fresh Hyprland clients/workspaces/monitors + per-process snapshot for Star Map.
set -euo pipefail

clients=$(hyprctl -j clients)
workspaces=$(hyprctl -j workspaces)
monitors=$(hyprctl -j monitors)

# Per-process resources: PID, PPID, CPU%, MEM%, RSS (KB), VSZ (KB), threads,
# elapsed seconds, command name. Process tree totals are computed in QML.
psmap=$(ps -eo pid=,ppid=,pcpu=,pmem=,rss=,vsz=,nlwp=,etimes=,comm= | jq -Rn '
  [inputs
   | try capture("^\\s*(?<pid>\\d+)\\s+(?<ppid>\\d+)\\s+(?<cpu>[0-9.]+)\\s+(?<pmem>[0-9.]+)\\s+(?<rss>\\d+)\\s+(?<vsz>\\d+)\\s+(?<nlwp>\\d+)\\s+(?<etimes>\\d+)\\s+(?<comm>.*)$") catch null
   | select(. != null)
   | { key: .pid,
       value: {
         pid: (.pid | tonumber),
         ppid: (.ppid | tonumber),
         cpu: (.cpu | tonumber),
         pmem: (.pmem | tonumber),
         rss: (.rss | tonumber),
         vsz: (.vsz | tonumber),
         nlwp: (.nlwp | tonumber),
         etimes: (.etimes | tonumber),
         comm: (.comm | sub("\\s+$"; ""))
       } }]
  | from_entries')

jq -n \
  --argjson clients "$clients" \
  --argjson workspaces "$workspaces" \
  --argjson monitors "$monitors" \
  --argjson ps "$psmap" \
  '{clients: $clients, workspaces: $workspaces, monitors: $monitors, ps: $ps}'
