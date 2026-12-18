#!/bin/bash
# SLES layer 05 - verify the hardware layer
source "$(dirname "$(readlink -f "$0")")/../../lib/common.sh"
set +e
fail=0; ok() { printf '  \e[32mok\e[0m   %s\n' "$1"; }; bad() { printf '  \e[31mFAIL\e[0m %s\n' "$1"; fail=1; }
PROFILE="${OMAGEEKO_HOST_PROFILE:-kvm-guest}"
PROFILE_ROOT=$(profile_dir "$PROFILE") || PROFILE_ROOT="$OMAGEEKO_SLES/hosts/$PROFILE"
HOST_PACKAGES="$PROFILE_ROOT/host.packages"
if systemd-detect-virt -q && [[ ! -f $HOST_PACKAGES ]]; then
  ok "virtual machine with profile $PROFILE: no hardware layer"
  exit 0
fi
reboot_pending && bad "a newer snapshot is waiting for a reboot"
if [[ -f $HOST_PACKAGES ]]; then
  while read -r p; do
    rpm -q --whatprovides "$p" &>/dev/null && ok "host package $p" || bad "host package $p missing"
  done < <(grep -vE '^[[:space:]]*(#|$)' "$HOST_PACKAGES")
fi
if [[ -d $PROFILE_ROOT/etc ]]; then
  while IFS= read -r -d '' f; do
    rel=${f#"$PROFILE_ROOT/etc"/}
    cmp -s "$f" "/etc/$rel" && ok "host profile /etc/$rel" || bad "host profile /etc/$rel differs"
  done < <(find "$PROFILE_ROOT/etc" -type f -print0 | sort -z)
fi
for p in usbmuxd imobiledevice-tools; do
  rpm -q "$p" &>/dev/null && ok "iPhone tethering: $p" || bad "iPhone tethering: $p missing"
done
for p in omageeko-hardware bluez-tools ipheth-kmp-default; do
  v=$(rpm -q --qf '%{VERSION}' "$p" 2>/dev/null) && ok "$p $v" || bad "$p not installed"
done
/usr/sbin/modinfo -k "$(uname -r)" ipheth &>/dev/null && ok "ipheth driver resolves for $(uname -r)" || bad "ipheth driver not found for $(uname -r) (KMP not built for this kABI?)"
[[ -x /usr/bin/bt-agent ]] && ok "bt-agent (Bluetooth pairing agent)" || bad "/usr/bin/bt-agent missing: pairing would loop"
for u in power-profiles-daemon.service omageeko-bt-device-privacy.service omageeko-bt-device-privacy.timer bluetooth.service; do
  systemctl is-enabled -q "$u" 2>/dev/null && ok "$u enabled" || bad "$u not enabled"
done
if [[ -f $HOST_PACKAGES ]] && grep -qxE '[[:space:]]*fprintd-pam[[:space:]]*' "$HOST_PACKAGES" && [[ $(target_dm running) == sddm ]]; then
  cmp -s /usr/share/omageeko-sles/pam.d/sddm-fingerprint /etc/pam.d/sddm && ok "greeter fingerprint: /etc/pam.d/sddm" || bad "greeter fingerprint: /etc/pam.d/sddm differs from omageeko-sles-sddm's"
  systemctl is-enabled -q omageeko-greeter-fingerprint.service && ok "omageeko-greeter-fingerprint.service enabled" || bad "omageeko-greeter-fingerprint.service not enabled"
fi
systemctl --user is-enabled -q bt-agent.service 2>/dev/null && ok "bt-agent.service (user) enabled" || bad "bt-agent.service (user) not enabled"
if grep -qE '\]: AppleT2x4 - ' /proc/asound/cards 2>/dev/null &&
   [[ -f /usr/share/alsa-card-profile/mixer/profile-sets/apple-t2x4.conf ]]; then
  t2_rule="${XDG_CONFIG_HOME:-$HOME/.config}/wireplumber/wireplumber.conf.d/90-apple-t2x4.conf"
  cmp -s "$OMAGEEKO_SLES/layers/05-hardware/90-apple-t2x4.conf" "$t2_rule" &&
    ok "Apple T2x4 WirePlumber rule" || bad "Apple T2x4 WirePlumber rule missing or different"
fi
if [[ -f $HOME/.config/omageeko/monitor-wake-kick ]]; then
  systemctl --user is-enabled -q omageeko-monitor-wake-kick.service && ok "monitor wake kick enabled" || bad "monitor wake kick not enabled"
  exe=$(systemctl --user show -P ExecStart omageeko-monitor-wake-kick.service | sed -n 's/.*path=\([^ ;]*\).*/\1/p')
  [[ -x $exe ]] && ok "monitor wake kick runs $exe" || bad "monitor wake kick ExecStart '${exe:-?}' missing (203/EXEC loop)"
fi
exit $fail
