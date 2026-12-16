#!/bin/bash
# Re-encode theme intros/loops that exceed libopenh264's Level 5.1 limits
# (level > 5.1 or more than 36456 macroblocks per frame), matching omageeko.spec's
# build-time re-encode. The SLES builder's ffmpeg lacks the native H.264 decoder
# and libx264, so the build leaves upstream's 4K Level 6.0 media untouched; the
# Arch distrobox (layer 06) has both. Called by layer 03 after deploying the
# tree (when the Arch box already exists) and by layer 06 after creating it.

set -euo pipefail

log() { printf '\e[1;34m[omageeko-sles]\e[0m %s\n' "$*"; }

command -v distrobox >/dev/null 2>&1 || exit 0
podman container exists omageeko-arch 2>/dev/null || exit 0

# Probe and transcode inside the Arch box (paths under $HOME are shared).
need=$(distrobox enter --name omageeko-arch -- bash -lc '
  for root in "$HOME/.local/share/omarchy/themes" "$HOME/.local/state/omarchy/current/theme"; do
    [[ -d $root ]] || continue
    while IFS= read -r -d "" f; do
      lvl=$(ffprobe -v error -select_streams v:0 -show_entries stream=level -of csv=p=0 "$f" 2>/dev/null || true)
      w=$(ffprobe -v error -select_streams v:0 -show_entries stream=width -of csv=p=0 "$f" 2>/dev/null || true)
      h=$(ffprobe -v error -select_streams v:0 -show_entries stream=height -of csv=p=0 "$f" 2>/dev/null || true)
      mbs=0
      [[ $w =~ ^[0-9]+$ && $h =~ ^[0-9]+$ ]] && mbs=$(( (w + 15) / 16 * ((h + 15) / 16) ))
      if [[ $lvl =~ ^[0-9]+$ ]] && (( lvl > 51 || mbs > 36456 )); then
        printf "%s\n" "$f"
      fi
    done < <(find "$root" -type f -name "*.mp4" -print0 2>/dev/null)
  done
' </dev/null) || true

if [[ -z $need ]]; then
  exit 0
fi

count=0
while IFS= read -r f; do
  [[ -n $f ]] || continue
  log "Re-encoding theme media to H.264 Level 5.1: ${f/#$HOME/\~}"
  distrobox enter --name omageeko-arch -- ffmpeg -y -v error -i "$f" \
    -vf "scale=3840:2160:force_original_aspect_ratio=decrease:force_divisible_by=2" \
    -c:v libx264 -profile:v high -level 5.1 -pix_fmt yuv420p -preset medium -crf 17 -an \
    "${f%.mp4}.omageeko-tmp.mp4" </dev/null
  mv -f "${f%.mp4}.omageeko-tmp.mp4" "$f"
  count=$((count + 1))
done <<<"$need"
log "Normalized $count theme media file(s) to libopenh264 Level 5.1"
