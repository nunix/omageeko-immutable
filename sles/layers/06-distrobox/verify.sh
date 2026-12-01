#!/bin/bash
# SLES layer 06 - verify the userland boxes
source "$(dirname "$(readlink -f "$0")")/../../lib/common.sh"
set +e
fail=0; ok() { printf '  \e[32mok\e[0m   %s\n' "$1"; }; bad() { printf '  \e[31mFAIL\e[0m %s\n' "$1"; fail=1; }
LAYER="$OMAGEEKO_SLES/layers/06-distrobox"
INI="$OMAGEEKO_SLES/hosts/${OMAGEEKO_HOST_PROFILE:-kvm-guest}/distrobox.ini"
[[ -f $INI ]] || INI="$LAYER/distrobox.ini"
STATE="$HOME/.local/state/omageeko"
ok "manifest: ${INI#$OMAGEEKO_IMM/}"

ini_get() {
  awk -v sec="$1" -v key="$2" '
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*\[/ { gsub(/[][[:space:]]/, ""); cur = $0; next }
    cur == sec { i = index($0, "="); if (!i) next
      k = substr($0, 1, i - 1); gsub(/[[:space:]]/, "", k); if (k != key) next
      v = substr($0, i + 1); sub(/^"/, "", v); sub(/"$/, "", v); print v }' "$INI"
}

cmp -s "$LAYER/omageeko-box@.service" "$HOME/.config/systemd/user/omageeko-box@.service" &&
  ok "omageeko-box@.service installed" || bad "omageeko-box@.service missing or differs from the layer"

while read -r box; do
  podman container exists "$box" 2>/dev/null && ok "[$box] exists" || { bad "[$box] missing"; continue; }
  systemctl --user is-enabled -q "omageeko-box@$box.service" && ok "[$box] starts at login" || bad "[$box] omageeko-box@$box.service not enabled"
  [[ $(podman inspect -f '{{.State.Running}}' "$box" 2>/dev/null) == true ]] && ok "[$box] running" || bad "[$box] not running"
  case $(ini_get "$box" image) in
    *archlinux*) list="$STATE/box-packages" ;;
    *) list="$STATE/twbox-packages" ;;
  esac
  for p in $(ini_get "$box" additional_packages); do
    grep -qx -- "$p" "$list" 2>/dev/null && ok "[$box] package $p" || bad "[$box] package $p not installed through its helper"
  done
  for b in $(ini_get "$box" exported_bins); do
    [[ -x $HOME/.local/bin/${b##*/} ]] && ok "[$box] exported ${b##*/}" || bad "[$box] ${b##*/} not exported"
  done
done < <(sed -n 's/^[[:space:]]*\[\([^]]*\)\][[:space:]]*$/\1/p' "$INI")

# The image picker (backgrounds, themes) drops every row without these
for c in vipsthumbnail ffmpegthumbnailer; do
  command -v "$c" >/dev/null && ok "$c on PATH (image picker thumbnails)" || bad "$c missing: the image picker shows nothing"
done
exit $fail
