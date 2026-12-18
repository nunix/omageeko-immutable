#!/bin/bash
# SLES layer 00 - bootstrap
# The desktop base a *minimal* SLES 16.1 Immutable install lacks (the KDE install
# brought it implicitly): audio, graphics, desktop services, XDG plumbing, icons,
# fonts, Flatpak, commands Omarchy scripts call (host.packages). Plus:
#   - graphical.target as the default target
#   - SDDM as display manager (decision D-1, like upstream Omarchy); its Omarchy
#     config and theme come with omageeko-sles-sddm (layer 03). Only when the next
#     boot has no display manager or already uses SDDM; OMAGEEKO_DM=sddm forces it.
#   - rebootmgr strategy off and transactional-update REBOOT_METHOD=none (decision D-3:
#     nightly updates are staged, reboots happen only when the user chooses)
#   - /home onto the /var btrfs (sles/tools/move-home-to-var): SLES's default layout keeps
#     /home on the small root btrfs with the snapshots and gives /var the rest of the disk.
#     Staged on the first run, while /home is nearly empty; the install's reboot switches
#     it. OMAGEEKO_MOVE_HOME=0 keeps /home where it is.
# Everything goes into the pending snapshot shared with layers 01-03; nothing
# changes when the next boot already matches.
#
# Usage: install.sh [--phase system|user|all]   (user = nothing to do)

source "$(dirname "$(readlink -f "$0")")/../../lib/common.sh"

LAYER_DIR="$OMAGEEKO_SLES/layers/00-bootstrap"
list() { grep -vE '^[[:space:]]*(#|$)' "$1"; }
parse_phase "$@"
[[ $PHASE == user ]] && { log "Layer 00 has no user part"; exit 0; }

require_sles_immutable

mapfile -t host < <(list "$LAYER_DIR/host.packages")
host_install "${host[@]}"

root=$(target_root)
sudo_cat() { sudo cat "$1" 2>/dev/null || true; }

# ---- display manager: SDDM (decision D-1, as upstream Omarchy). Its Omarchy
# config + theme (Wayland greeter in Hyprland) is omageeko-sles-sddm, installed
# by layer 03 once built. A host with another display manager keeps it.
dm=$(target_dm)
use_sddm=0
if [[ ${OMAGEEKO_DM:-} == sddm || $dm == none || $dm == sddm ]]; then
  use_sddm=1
else
  log "Display manager already set ($dm); keeping it (OMAGEEKO_DM=sddm to replace it)"
fi
(( use_sddm )) && host_install sddm-qt6
root=$(target_root)

changes=()
script=""
# sddm.service itself, not SUSE's display-manager-legacy wrapper: xdm's %post (pulled in
# by sddm-qt6) points display-manager.service at the wrapper, which only conflicts with
# getty@tty7. SDDM takes VT1, so getty@tty1 starts at the end of boot, hangs up VT1 and
# kills the greeter (SIGHUP). sddm.service has Conflicts=getty@tty1.
if (( use_sddm )) && [[ $(sudo readlink "$root/etc/systemd/system/display-manager.service" 2>/dev/null) != */sddm.service ]]; then
  changes+=("sddm as display-manager.service")
  script+="rm -f /etc/systemd/system/display-manager.service
systemctl enable sddm.service
"
fi
if [[ $(sudo readlink "$root/etc/systemd/system/default.target" 2>/dev/null) != */graphical.target ]]; then
  changes+=("graphical.target")
  script+="systemctl set-default graphical.target
"
fi
want_rbm=$'[rebootmgr]\nstrategy=off'
if [[ $(sudo_cat "$root/etc/rebootmgr.conf") != "$want_rbm" ]]; then
  changes+=("rebootmgr strategy off")
  script+="printf '%s\n' '[rebootmgr]' 'strategy=off' > /etc/rebootmgr.conf
"
fi
# D-3 extended (2026-12-18): transactional-update.timer still stages SLE updates nightly,
# but its unit passes 'reboot' to transactional-update, and an explicit rebootmgrctl
# request reboots in the maintenance window even with strategy=off. REBOOT_METHOD=none
# ignores the request; the bar's reboot widget (nunix.reboot) shows when a snapshot waits.
want_tu=$'# omageeko: stage nightly updates, never reboot on our behalf (decision D-3).\n# The user reboots from the bar keep-watch reboot icon when a new snapshot is ready.\nREBOOT_METHOD=none'
if [[ $(sudo_cat "$root/etc/transactional-update.conf") != "$want_tu" ]]; then
  changes+=("transactional-update REBOOT_METHOD=none")
  script+="install -Dm644 /dev/stdin /etc/transactional-update.conf <<'OMAGEEKO_EOF'
$want_tu
OMAGEEKO_EOF
"
fi
# /usr/share/polkit-1/rules.d/50-default.rules ships polkit._suse_admin_groups = [] (the
# POLKIT_ADMIN_GROUPS entry it reads is gone from /etc/sysconfig/security), so the only admin
# identity left is unix-user:0. root's password is locked on SLES, so every auth_admin prompt
# (adding a Wi-Fi network from the bar, pkexec, Flatpak admin actions) rejects the user's correct
# password. Rule files are read in name order: 49-* is evaluated before 50-default.rules.
polkit_rule=/etc/polkit-1/rules.d/49-omageeko-wheel-admin.rules
want_polkit=$(cat <<'OMAGEEKO_EOF'
// omageeko: SLES leaves polkit's admin group list empty (50-default.rules), which makes root the
// only identity an auth_admin prompt accepts. root has no password, so grant the openSUSE default
// instead: members of wheel are the administrators and authenticate with their own password.
polkit.addAdminRule(function(action, subject) {
    if (subject.isInGroup('wheel'))
        return ['unix-user:' + subject.user];
    return ['unix-user:0'];
});
OMAGEEKO_EOF
)
if [[ $(sudo_cat "$root$polkit_rule") != "$want_polkit" ]]; then
  changes+=("polkit: wheel authenticates as itself")
  script+="install -Dm644 /dev/stdin $polkit_rule <<'OMAGEEKO_EOF'
$want_polkit
OMAGEEKO_EOF
"
fi

if (( ${#changes[@]} )); then
  log "System configuration: ${changes[*]}"
  tu_run "$script"
else
  log "System configuration already in place"
fi

# ---- /home onto the /var btrfs (own snapshot: tukit's /etc merge would drop the fstab edit)
"$OMAGEEKO_SLES/tools/move-home-to-var" stage --auto

finish_layer sles/layers/00-bootstrap/verify.sh
