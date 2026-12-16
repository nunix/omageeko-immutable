#!/bin/bash
# SLES layer 06 - distrobox (userland)
# The userland boxes from one distrobox assemble manifest: sles/hosts/<profile>/distrobox.ini
# when the host profile has one, else this layer's distrobox.ini.
#   - creates each missing box (distrobox assemble create; existing boxes are kept)
#   - runs its pre_init_hooks as root (idempotent: vendor repos), also in existing boxes
#   - installs additional_packages through omageeko-box / omageeko-twbox, which export the
#     packages' commands and launchers and record them (omarchy pkg drop, omageeko-update)
#   - exports exported_bins that are missing from ~/.local/bin
#   - starts every box at login: omageeko-box@<name>.service (user unit); instances for boxes
#     no longer in the manifest are disabled
# No snapshot: boxes live in podman's user storage, the rest in $HOME.

source "$(dirname "$(readlink -f "$0")")/../../lib/common.sh"
source "$OMAGEEKO_SLES/lib/userland.sh"

LAYER="$OMAGEEKO_SLES/layers/06-distrobox"
PROFILE="${OMAGEEKO_HOST_PROFILE:-kvm-guest}"
# External profile root (OMAGEEKO_HOSTS_DIR) first, then sles/hosts (lib/common.sh: profile_dir)
PROFILE_ROOT=$(profile_dir "$PROFILE") || PROFILE_ROOT="$OMAGEEKO_SLES/hosts/$PROFILE"
INI="$PROFILE_ROOT/distrobox.ini"
[[ -f $INI ]] || INI="$LAYER/distrobox.ini"
UNIT=omageeko-box@.service
UNIT_DIR="$HOME/.config/systemd/user"
BIN="$HOME/.local/bin"

parse_phase "$@"
[[ $PHASE == system ]] && { log "Layer 06 has no system part"; exit 0; }

require_sles_immutable
command -v podman >/dev/null && command -v distrobox >/dev/null || die "podman/distrobox missing (sles/install.sh preflight installs them)"
[[ -x $OMARCHY_USER_PATH/bin/omageeko-box && -x $OMARCHY_USER_PATH/bin/omageeko-twbox ]] || die "Run sles/layers/03-omarchy first"
export PATH="$OMARCHY_USER_PATH/bin:$BIN:$PATH"

# ini_sections / ini_get <section> <key>: the manifest as distrobox assemble reads it
# (key=value, optional surrounding quotes, repeated keys accumulate)
ini_sections() { sed -n 's/^[[:space:]]*\[\([^]]*\)\][[:space:]]*$/\1/p' "$INI"; }
ini_get() {
  awk -v sec="$1" -v key="$2" '
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*\[/ { gsub(/[][[:space:]]/, ""); cur = $0; next }
    cur == sec {
      i = index($0, "="); if (!i) next
      k = substr($0, 1, i - 1); gsub(/[[:space:]]/, "", k)
      if (k != key) next
      v = substr($0, i + 1); sub(/^"/, "", v); sub(/"$/, "", v)
      print v
    }' "$INI"
}

log "Boxes from $INI"
mapfile -t boxes < <(ini_sections)
(( ${#boxes[@]} )) || die "No boxes in $INI"

for box in "${boxes[@]}"; do
  image=$(ini_get "$box" image | tail -n1)
  [[ -n $image ]] || die "[$box] has no image in $INI"
  case $image in
    *archlinux*) helper=omageeko-box; export OMAGEEKO_BOX=$box ;;
    *opensuse/tumbleweed*) helper=omageeko-twbox; export OMAGEEKO_TWBOX=$box ;;
    *) die "[$box] $image: only Arch (omageeko-box) and Tumbleweed (omageeko-twbox) boxes are managed" ;;
  esac

  if podman container exists "$box" 2>/dev/null; then
    log "[$box] exists"
    # Hooks the box was created without (or before they were in the manifest)
    while IFS= read -r hook; do
      [[ -n $hook ]] || continue
      distrobox enter --name "$box" -- sudo sh -c "$hook" </dev/null || die "[$box] pre_init_hook failed: $hook"
    done < <(ini_get "$box" pre_init_hooks)
  else
    log "[$box] creating from $image (first start installs its packages, a few minutes)"
    distrobox assemble create --file "$INI" --name "$box" </dev/null
    podman container exists "$box" 2>/dev/null || die "[$box] distrobox assemble did not create it"
  fi

  # Repo/keyring setup of the helper (Omarchy's repo in the Arch box), then the packages
  "$helper" ensure </dev/null
  read -r -a pkgs <<<"$(ini_get "$box" additional_packages | tr '\n' ' ')"
  if (( ${#pkgs[@]} )); then
    log "[$box] packages: ${pkgs[*]}"
    "$helper" install "${pkgs[@]}" </dev/null
  fi

  read -r -a bins <<<"$(ini_get "$box" exported_bins | tr '\n' ' ')"
  for b in "${bins[@]}"; do
    [[ -e $BIN/${b##*/} ]] && continue
    distrobox enter --name "$box" -- distrobox-export --bin "$b" --export-path "$BIN" </dev/null >/dev/null ||
      die "[$box] could not export $b"
    log "[$box] exported ${b##*/}"
  done
done

# ---- start the boxes at login
mkdir -p "$UNIT_DIR"
if ! cmp -s "$LAYER/$UNIT" "$UNIT_DIR/$UNIT"; then
  install -m 0644 "$LAYER/$UNIT" "$UNIT_DIR/$UNIT"
  log "Installed $UNIT_DIR/$UNIT"
fi
systemctl --user daemon-reload
for wants in "$UNIT_DIR"/default.target.wants/omageeko-box@*.service; do
  [[ -e $wants || -L $wants ]] || continue
  inst=$(basename "$wants" .service); inst=${inst#omageeko-box@}
  printf '%s\n' "${boxes[@]}" | grep -qx -- "$inst" && continue
  log "Disabling omageeko-box@$inst.service (no longer in the manifest)"
  systemctl --user disable --now "omageeko-box@$inst.service" || true
done
for box in "${boxes[@]}"; do
  systemctl --user enable --now "omageeko-box@$box.service"
done

# The Arch box has ffmpeg with the native H.264 decoder + libx264: normalize any
# Level 6.0 theme intros/loops layer 03 could not re-encode in the SLES builder.
bash "$OMAGEEKO_SLES/layers/03-omarchy/theme-media-normalize.sh"

log "Layer 06 done. Run layers/06-distrobox/verify.sh"
