#!/bin/bash
# SLES layer 03 - verify the userland Omarchy tree
source "$(dirname "$(readlink -f "$0")")/../../lib/common.sh"
source "$OMAGEEKO_SLES/lib/userland.sh"
set +e
fail=0; ok() { printf '  \e[32mok\e[0m   %s\n' "$1"; }; bad() { printf '  \e[31mFAIL\e[0m %s\n' "$1"; fail=1; }
reboot_pending && bad "a newer snapshot is waiting for a reboot"
v=$(rpm -q --qf '%{VERSION}-%{RELEASE}' omageeko-sles 2>/dev/null) && ok "omageeko-sles $v" || bad "omageeko-sles not installed"
[[ -f /usr/share/wayland-sessions/omarchy.desktop ]] && ok "session entry" || bad "session entry missing"
[[ -f /etc/pam.d/omarchy-lock-password ]] && ok "lock PAM" || bad "lock PAM missing"
if [[ $(target_dm running) == sddm ]]; then
  rpm -q omageeko-sles-sddm &>/dev/null && ok "omageeko-sles-sddm (Omarchy greeter + theme)" || bad "omageeko-sles-sddm not installed"
  # Upstream 4.6 dropped default/sddm/* (greetd + splash); D-1 keeps SDDM, so the
  # theme is a frozen vendored copy and there is no upstream file to compare with.
  # Check the install and the omageeko fingerprint patch instead.
  for f in /usr/share/sddm/themes/omarchy/Main.qml /usr/share/sddm/themes/omarchy/theme.conf \
           /usr/share/sddm/hyprland.lua /etc/sddm.conf.d/10-omarchy.conf; do
    [[ -f $f ]] && ok "SDDM $f" || bad "SDDM file missing: $f"
  done
  grep -q 'fingerprintReady' /usr/share/sddm/themes/omarchy/Main.qml &&
    ok "SDDM theme carries the fingerprint login patch" ||
    bad "SDDM theme is missing omageeko's fingerprint patch (packages/omageeko-sles/sddm)"
fi
for p in omageeko omageeko-settings omageeko-session; do
  rpm -q "$p" &>/dev/null && bad "$p is installed on the host (option B keeps it in userland)"
done
want=$(sed -n 's/^commit=//p' "$OMAGEEKO_ROOT/upstream.lock")
have=$(cat "$OMAGEEKO_USER_DATA/upstream-commit" 2>/dev/null)
[[ -f $OMARCHY_USER_PATH/version && -n $want && $have == "$want"* ]] && ok "OMARCHY_PATH tree: Omarchy $(omarchy_release), as pinned in upstream.lock" ||
  bad "deployed Omarchy ${have:0:12} differs from the upstream.lock pin ${want:0:12} (OMAGEEKO_REDEPLOY=1 sles/layers/03-omarchy/install.sh --phase user)"
links=$(find "$OMARCHY_USER_PATH/bin" -maxdepth 1 -type l | wc -l)
(( links == 0 )) && ok "bin/ holds real files ($(ls "$OMARCHY_USER_PATH/bin" | wc -l) commands)" || bad "$links symlinks in bin/"
left=$(grep -rlE '/usr/share/omarchy([^-[:alnum:]_]|$)|/usr/bin/omarchy-' "$OMARCHY_USER_PATH"/{bin,default,shell,config} 2>/dev/null | wc -l)
(( left == 0 )) && ok "no packaged paths left in the tree" || bad "$left files still reference /usr/share/omarchy or /usr/bin/omarchy-"
grep -q 'omageeko-sles: commands live' "$OMARCHY_USER_PATH/default/bash/env-bootstrap" && ok "env-bootstrap puts \$OMARCHY_PATH/bin on PATH" || bad "env-bootstrap not adapted"
out=$(env -i HOME="$HOME" bash -c ". $OMARCHY_USER_PATH/default/bash/env-bootstrap; echo \$OMARCHY_PATH; command -v omarchy-version")
[[ $out == "$OMARCHY_USER_PATH"$'\n'"$OMARCHY_USER_PATH/bin/omarchy-version" ]] && ok "bootstrap resolves OMARCHY_PATH and commands" || bad "bootstrap: $out"
[[ -f $HOME/.config/uwsm/env.d/10-omarchy ]] && ok "uwsm env.d (user)" || bad "uwsm env.d missing"
[[ -f $HOME/.config/systemd/user/omarchy-shell.service || -n $(ls "$HOME"/.config/systemd/user/omarchy-*.service 2>/dev/null) ]] && ok "user units" || bad "user units missing"
grep -qi "JetBrainsMono Nerd Font" <<<"$(fc-list : family)" && ok "font: JetBrainsMono Nerd Font" || bad "JetBrainsMono Nerd Font missing"
# Ghostty bundle: runs, resolves every library (bundled libadwaita via RPATH), integrated
v=$("$GHOSTTY_HOME/bin/ghostty" --version 2>/dev/null | head -1) && ok "Ghostty bundle: $v" || bad "Ghostty bundle does not run"
missing=$(ldd "$GHOSTTY_HOME/bin/ghostty" 2>/dev/null | grep 'not found')
[[ -z $missing ]] && ok "Ghostty libraries all resolve" || bad "Ghostty: $missing"
ldd "$GHOSTTY_HOME/bin/ghostty" | grep -qE "libadwaita-1\.so\.0 => $GHOSTTY_HOME/(bin/\.\./)?lib/" && ok "libadwaita from the bundle (RPATH)" || bad "libadwaita not from the bundle"
rpm -q ghostty &>/dev/null && bad "ghostty RPM installed on the host (it belongs in userland)"
[[ -f $HOME/.local/share/applications/com.mitchellh.ghostty.desktop ]] && ok "Ghostty desktop entry" || bad "Ghostty desktop entry missing"
[[ -f $HOME/.terminfo/x/xterm-ghostty || -f $HOME/.terminfo/78/xterm-ghostty ]] && ok "terminfo xterm-ghostty" || bad "terminfo xterm-ghostty missing"
# 4.6 migration gate: the overlay replacement honours the shared decisions and
# the SLES overrides; an unpatched omarchy-migrate would run Arch-only scripts.
[[ -x $OMARCHY_USER_PATH/bin/omarchy-migrate ]] && ok "omarchy-migrate overlay" || bad "omarchy-migrate overlay missing"
[[ -f $OMAGEEKO_USER_DATA/migrations.tsv && -f $OMAGEEKO_USER_DATA/migrations-sles.tsv ]] &&
  ok "migration decisions (shared + SLES)" || bad "migration decisions missing in $OMAGEEKO_USER_DATA"
grep -q 'omageeko-sles' "$OMARCHY_USER_PATH/bin/omarchy-theme-set-splash" &&
  ok "4.6 splash command stubbed (SDDM + GRUB/Plymouth)" ||
  bad "omarchy-theme-set-splash is not the SLES stub"
# tree-40-live-background-picker.patch: LIVE badge and animated previews in the picker
grep -q 'live_video_for' "$OMARCHY_USER_PATH/bin/omarchy-menu-images" &&
  grep -q 'liveBadge' "$OMARCHY_USER_PATH/shell/plugins/image-picker/ImagePicker.qml" &&
  grep -q 'livePreviewPath' "$OMARCHY_USER_PATH/shell/plugins/image-picker/ImagePickerModel.js" &&
  [[ -x $OMARCHY_USER_PATH/shell/plugins/image-picker/live-preview.sh ]] &&
  ok "live background picker patch (LIVE badge + previews)" ||
  bad "live background picker patch missing (tree-40-live-background-picker.patch)"
# 4.6 desktop apps the shell and the default mimeapps call.
for p in qtengine omarchy-screensaver; do
  rpm -q "$p" &>/dev/null && ok "host app: $p" || bad "host app missing: $p (sles layer 02)"
done
for p in omaview plain; do
  rpm -q "$p" &>/dev/null && ok "host app: $p" || bad "host app missing: $p (sles layer 02)"
done
exit $fail
