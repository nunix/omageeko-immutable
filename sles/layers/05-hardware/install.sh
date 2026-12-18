#!/bin/bash
# SLES layer 05 - hardware (bare metal)
# What omageeko's Tumbleweed layer 05 does, the immutable way:
#   system (one pending snapshot, stacked with layers 00-03):
#     - hosts/<profile>/host.packages (machine-specific: fingerprint, bolt, fwupd, ...)
#     - omageeko-hardware (built with omageeko in layer 03): UCM audio labels, display I2C
#       access for ddcutil, monitor wake kick, Bluetooth LE Device Privacy Mode helper
#     - bluez-tools (built in layer 02): bt-agent, the pairing agent Omarchy's
#       bt-agent.service runs; without it pairing loops
#     - power-profiles-daemon and omageeko-bt-device-privacy.{service,timer} enabled
#     - iPhone USB tethering: usbmuxd + imobiledevice-tools (Package Hub) and ipheth-kmp-default
#       (built in layer 02: SLES's kernel has CONFIG_USB_IPHETH off); omageeko's +extras
#   user: monitor wake kick for profiles that list monitors, WirePlumber rule for Apple T2x4
# Runs on bare metal, or in a VM when the profile has host.packages (rehearsal);
# otherwise it's a no-op. Firmware is already in a minimal SLES (kernel-firmware-all).
# Not here (manual, interactive): fingerprint enrollment (omarchy-setup-security-fingerprint).
# Usage: install.sh [--phase system|user|all]

source "$(dirname "$(readlink -f "$0")")/../../lib/common.sh"

LAYER_DIR="$OMAGEEKO_SLES/layers/05-hardware"
PROFILE="${OMAGEEKO_HOST_PROFILE:-kvm-guest}"
# External profile root (OMAGEEKO_HOSTS_DIR) first, then sles/hosts (lib/common.sh: profile_dir)
PROFILE_ROOT=$(profile_dir "$PROFILE") || PROFILE_ROOT="$OMAGEEKO_SLES/hosts/$PROFILE"
HOST_PACKAGES="$PROFILE_ROOT/host.packages"
# Host profile /etc files (hardware facts: modprobe.d options, ...) installed by the system phase
PROFILE_ETC="$PROFILE_ROOT/etc"
# every bare-metal profile, like omageeko's layer 05 extras
COMMON_PACKAGES=(usbmuxd imobiledevice-tools)
SYSTEM_UNITS=(power-profiles-daemon.service omageeko-bt-device-privacy.service omageeko-bt-device-privacy.timer)
# Fingerprint login at the SDDM greeter (omageeko-sles-sddm, layer 03): profiles with fprintd-pam
FP_PAM_SRC=/usr/share/omageeko-sles/pam.d/sddm-fingerprint
fingerprint_login() {
  [[ -f $HOST_PACKAGES ]] && grep -qxE '[[:space:]]*fprintd-pam[[:space:]]*' "$HOST_PACKAGES" &&
    [[ $(target_dm) == sddm ]]
}

parse_phase "$@"
require_sles_immutable

if systemd-detect-virt -q && [[ ! -f $HOST_PACKAGES ]]; then
  log "Virtual machine with profile $PROFILE: no hardware layer"
  exit 0
fi

if [[ $PHASE != user ]]; then
  pkgs=("${COMMON_PACKAGES[@]}")
  [[ -f $HOST_PACKAGES ]] && mapfile -t -O ${#pkgs[@]} pkgs < <(grep -vE '^[[:space:]]*(#|$)' "$HOST_PACKAGES")
  host_install "${pkgs[@]}"
  install_from_repo 05 omageeko-hardware bluez-tools ipheth-kmp-default
  root=$(target_root)
  fingerprint_login && SYSTEM_UNITS+=(omageeko-greeter-fingerprint.service)
  # /etc is per snapshot here: write it inside the transaction, not on the running system
  if fingerprint_login && ! sudo cmp -s "$root$FP_PAM_SRC" "$root/etc/pam.d/sddm"; then
    log "Fingerprint login at the greeter: /etc/pam.d/sddm from omageeko-sles-sddm"
    tu_run "install -m644 $FP_PAM_SRC /etc/pam.d/sddm"
    root=$(target_root)
  fi
  # Host profile etc/ tree (e.g. modprobe.d options for this machine's keyboard)
  if [[ -d $PROFILE_ETC ]]; then
    while IFS= read -r -d '' f; do
      rel=${f#"$PROFILE_ETC"/}
      root=$(target_root)
      sudo cmp -s "$f" "$root/etc/$rel" 2>/dev/null && continue
      log "Host profile $PROFILE: /etc/$rel"
      content=$(<"$f")
      tu_run "install -Dm644 /dev/stdin /etc/$rel <<'OMAGEEKO_PROFILE_EOF'
$content
OMAGEEKO_PROFILE_EOF"
    done < <(find "$PROFILE_ETC" -type f -print0 | sort -z)
  fi
  todo=()
  for u in "${SYSTEM_UNITS[@]}"; do
    sudo systemctl --root="$root" is-enabled -q "$u" 2>/dev/null || todo+=("$u")
  done
  if (( ${#todo[@]} )); then
    log "Enabling ${todo[*]}"
    tu_run "systemctl enable ${todo[*]}"
  fi
  [[ $PHASE == system ]] && { finish_layer "sles/layers/05-hardware/install.sh --phase user"; exit 0; }
fi

# ---- user: iPhone tethering activation, audio, Bluetooth pairing agent, monitor wake kick
# usbmuxd is udev-activated on ACTION=add only (its unit has no [Install], so it cannot
# be enabled): a phone already plugged in when the packages landed -- or before this
# snapshot booted -- never gets an add event, stays in its PTP configuration and no
# ipheth interface appears (the old "replug it" gotcha). Replay add for any connected
# iPhone so udev starts usbmuxd and switches the phone out of PTP; no replug needed.
if [[ -f /usr/lib/systemd/system/usbmuxd.service ]]; then
  for d in /sys/bus/usb/devices/*; do
    [[ -f $d/idVendor && -f $d/idProduct ]] || continue
    [[ $(cat "$d/idVendor") == 05ac && $(cat "$d/idProduct") == 12a* ]] || continue
    log "iPhone present at ${d##*/}: replaying udev add so usbmuxd starts"
    sudo sh -c "printf add > ${d}/uevent"
  done
fi
if grep -qE '\]: AppleT2x4 - ' /proc/asound/cards 2>/dev/null &&
   [[ -f /usr/share/alsa-card-profile/mixer/profile-sets/apple-t2x4.conf ]]; then
  t2_rule="${XDG_CONFIG_HOME:-$HOME/.config}/wireplumber/wireplumber.conf.d/90-apple-t2x4.conf"
  if ! cmp -s "$LAYER_DIR/90-apple-t2x4.conf" "$t2_rule"; then
    [[ ! -e $t2_rule ]] || cp -a --no-preserve=context,xattr "$t2_rule" "$t2_rule.bak.$(date +%s)"
    install -Dm644 "$LAYER_DIR/90-apple-t2x4.conf" "$t2_rule"
    log "Apple T2x4 audio rule installed; applies the next time WirePlumber starts"
  fi
fi

systemctl --user daemon-reload
# Omarchy enables bt-agent.service at the first login (install/user/first-run); enable it now
# so pairing works from that login on and verify can check it
if systemctl --user cat bt-agent.service &>/dev/null && ! systemctl --user is-enabled -q bt-agent.service 2>/dev/null; then
  systemctl --user enable bt-agent.service
  log "Bluetooth pairing agent (bt-agent.service) enabled"
fi
# the host profile's monitor list arrives with layer 04
if [[ -f $HOME/.config/omageeko/monitor-wake-kick ]]; then
  if ! systemctl --user is-enabled -q omageeko-monitor-wake-kick.service 2>/dev/null; then
    systemctl --user enable omageeko-monitor-wake-kick.service
    log "Monitor wake kick enabled for: $(grep -vE '^[[:space:]]*(#|$)' "$HOME/.config/omageeko/monitor-wake-kick" | tr '\n' ' ')"
  fi
fi

finish_layer sles/layers/05-hardware/verify.sh
