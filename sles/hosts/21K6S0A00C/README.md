# 21K6S0A00C — Lenovo ThinkPad P14s Gen 4 (AMD), bare metal

Picked automatically by `sles/install.sh` when `/sys/class/dmi/id/product_name` is
`21K6S0A00C` (or with `--profile 21K6S0A00C`). Taken from the same laptop's live
Tumbleweed setup on 2026-11-15 (omageeko `hosts/21K6S0A00C` + the live `~/.config`).

**This profile describes this machine only.** Before reusing any of it on other hardware, read
[../README.md](../README.md): the monitor rules, the fingerprint greeter branch and
`kernel-default-extra` are facts about this laptop, not defaults.

User files (layer 04 copies them into `$HOME`; differing files are backed up):

- `hypr/monitors.lua`: the desk with 3 screens. DP-8 (Samsung C27G7, 2560x1440@240) |
  DP-9 + HDMI-A-1 (Odyssey G9 `LS49AG95` in picture-by-picture: two 2560x1440@60 halves).
  DP-9 anchors at 0x0, the laptop panel eDP-1 sits centred below. The catch-all rule
  (`output = ""`, preferred, auto) covers the laptop alone and any other screen. Scale
  auto, `GDK_SCALE=2`. Omarchy's internal-monitor toggle (Super menu) decides whether
  eDP-1 is on while docked; undocked it's the only screen.
  The dock renumbers its DP MST connectors between plugs (DP-8/DP-9 became DP-10/DP-11
  on 2026-12-02), so the C27G7 and the G9's DP half are matched by `desc:` (make, model,
  serial). Both G9 halves share one description: the HDMI-A-1 name rule comes after the
  G9 `desc:` rule and wins for the HDMI half, as Hyprland applies the last matching rule.
  Per-monitor workspace blocks (`~/.local/state/omarchy/monitors/workspaces`) can't tell
  the G9 halves apart either: the one whose connector sorts first (the DP half) gets the
  plain identity, the HDMI half `... #2`. If the middle and right screens show each
  other's workspaces, swap those two block numbers in that file, move the workspaces
  (`hyprctl dispatch "hl.dsp.workspace.move({ workspace = 'N', monitor = 'HDMI-A-1' })"`)
  and `hyprctl reload`.
- `hypr/bindings.lua`: the MX thumb-wheel workspace carousel, column swap, autoclicker
  (`~/.local/bin/autoclicker`, not part of omageeko: the key does nothing until it's
  there), legacy dictation keys (only when dictation is installed).
- `hypr/input.lua`: Mac-like touchpad (natural scroll, clickfinger, 3-finger swipes).
- `omarchy/shell.json`: the live bar layout; dock pins Files (`folio`) and Brave
  (`brave-browser`) instead of Nautilus and Chromium. Also carries the EVE dock
  overrides: `"plugins": [{"id":"nunix.evedock","speedMode":"net"}]`,
  `"disabledPlugins": ["omarchy.dock"]` (the stock dock stays installed but off;
  re-enable with `omarchy plugin disable nunix.evedock && omarchy plugin enable omarchy.dock`).
- `omageeko/monitor-wake-kick`: the G9 drops HDMI-A-1 after deep standby and stays dark;
  `omageeko-monitor-wake-kick.service` (omageeko-hardware, enabled by layer 05) cycles
  DPMS when it reconnects.
- `omarchy/plugins/nunix-sysmon`: bar resource monitor (Quickshell plugin, bar-widget kind,
  id `nunix.sysmon`). Reads `/proc` + `/sys` only. Bar label shows CPU/memory by default
  (per-widget `show*` toggles live inline in the shell.json entry); click opens a pane with
  sparklines, meters, temperature (k10temp/amdgpu/nvme), disk, battery, a left/middle/right
  position picker and the bar-icon tiles.
- `omarchy/plugins/nunix-reboot`: reboot indicator (id `nunix.reboot`, next to the clock). Runs
  `reboot-pending` (snapper default snapshot != booted snapshot) and shows a restart icon while a
  staged SLE update is waiting; click -> Restart now / Later. Pairs with layer 00's
  `/etc/transactional-update.conf` `REBOOT_METHOD=none`, so nightly updates stage but never reboot.
- `omarchy/plugins/nunix-meet`: Google Meet bar widget (id `nunix.meet`). Left click opens
  `meet.google.com/new` as a Brave web app, reads the meeting code from the window title and
  copies the link (browser's Google session, no OAuth). Right click: window position
  (tiled/floating/corner), up to 3 favorites, last 3-5 meetings (`recentCount`), Google
  sign-in. History in `~/.local/state/nunix-meet/sessions.json`.
- `omarchy/themes/eve-online/`: the EVE Online theme — Photon UI `colors.toml`,
  translucent `shell.toml`/`hyprland.lua`, terminal overrides (0.82 opacity), and
  eight 4K telescope backgrounds (`backgrounds/`). The first,
  `1-webb-stephan-quintet.jpg`, has an official ESA/Webb 4K pan intro
  (`backgrounds/intros/1-webb-stephan-quintet.mp4`, 6.9 s H.264 Level 5.1);
  the background picker marks it LIVE and previews it via layer 03's
  `tree-40-live-background-picker.patch`.
- `omarchy/hooks/theme-set.d/22-eve-online-font`: while the `eve-online` theme is
  active, installs `~/.config/fontconfig/conf.d/40-eve-online.conf` mapping
  generic `monospace`/`sans-serif` to Eve Sans Neue (loaded before
  `50-omarchy.conf`); removes it on other themes. If the font is missing (fresh
  install) it writes nothing. Terminals keep JetBrainsMono Nerd Font.
- `local/bin/eve-font-install`: installs CCP's Eve Sans Neue user-locally into
  `~/.local/share/fonts/eve-sans-neue/` (from `~/Work/eve-online-theme/fonts/`
  when present, else downloads the EVE client font archive) and re-runs the
  theme-set hook. The CCP font is **not** in the repo (not redistributable);
  run this once after a reinstall.
- `omarchy/plugins/nunix.evedock/`: EVE ship dock (Quickshell service plugin
  `nunix.evedock`, replaces `omarchy.dock`). Half-circle dome HUD: three
  30-segment rounded-rectangle arcs (cyan shield = memory, amber armour = CPU,
  green→amber→red hull = temperature), `‹ NET ›`/`‹ DISK ›` toggle in MB/s
  (click caption/speed; persisted as `speedMode` in the plugin's shell.json
  entry), `MEM`/`CPU`/`TEMP` text readouts (TEMP centred below), app slots
  orbiting the dome with SUSE-green `#30ba78` rims on open/active apps
  (click launch/focus, middle-click new window, right-click menu, drag
  reorder). Visibility follows `dock.visibility` (`hidden` reveals from the
  bottom edge).
- `theme` eve-online, `terminal` ghostty, `browser` brave.

Host (layer 05, one snapshot): `host.packages` (fingerprint, bolt, fwupd, SOF firmware,
ddcutil), plus on every bare-metal machine `omageeko-hardware` (UCM audio labels, display
I2C access, G9 wake kick, Bluetooth LE Device Privacy Mode) and `bluez-tools`
(`bt-agent`, the pairing agent Omarchy's `bt-agent.service` runs); power-profiles-daemon
and the BLE privacy timer enabled.

- `etc/modprobe.d/omarchy-toprow.conf`: external AULA-S75Pro Bluetooth keyboard identifies as
  an Apple keyboard (`05AC:024F`), so `hid_apple` applies Apple's media-key F-row by default
  (`fnmode=3`). `fnmode=2` makes the top row send F1-F12 and Fn the media keys. Same file
  `omarchy-device-keyboard-toprow fnkeys` writes (run it with `--no-rebuild`: SLES boots GRUB2,
  `omarchy-boot-rebuild` has no backend; `hid_apple` loads on BT connect after `/etc` is mounted).

Manual after the install: run `~/.local/bin/eve-font-install` for the EVE Sans Neue
font (the theme, hook, plugin and backgrounds are in this profile; the CCP font is not),
fingerprint enrollment (`omarchy-setup-security-fingerprint`; on a reinstall first
`sles/tools/fprint-clear-storage --wipe`: the sensor keeps the old prints), Bluetooth
pairing (MX Master / MX Keys reconnect after sleep thanks to the privacy timer).

SUSE InfraVPN: `home/.local/bin/suse-vpn` (bar widget `suse-vpn` in shell.json) plus the
NetworkManager-openvpn packages in `host.packages`. The secrets are not in the repo: download the
`.ovpn`, `SUSE_Trust_Root.crt` and `ta.key` together, then `suse-vpn setup ~/Downloads/*.ovpn`
(installs them into /etc/openvpn, imports the profile, adds the NetworkManager polkit rule).
