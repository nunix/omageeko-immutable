# 21K6S0A00C — Lenovo ThinkPad P14s Gen 4 (AMD), bare metal

Picked automatically by `sles/install.sh` when `/sys/class/dmi/id/product_name` is
`21K6S0A00C` (or with `--profile 21K6S0A00C`). Taken from the same laptop's live
Tumbleweed setup on 2026-11-15 (omageeko `hosts/21K6S0A00C` + the live `~/.config`).

**This profile describes this machine only.** Before reusing any of it on other hardware, read
[../README.md](../README.md): the monitor rules, the fingerprint greeter branch and
`kernel-default-extra` are facts about this laptop, not defaults.

User files (layer 04 copies them into `$HOME`; differing files are backed up):

- `hypr/monitors.lua`: the desk with 3 screens. DP-8 (Samsung C27G7, 2560x1440@144) |
  DP-9 + HDMI-A-1 (Odyssey G9 `LS49AG95` in picture-by-picture: two 2560x1440@120 halves).
  Both G9 halves report 2560x1440@59.95 as their preferred mode, so 120 is explicit.
  DP-8 is 144, not its 240 maximum: DP-8 and DP-9 share the Lenovo dock's DP link, and
  240 + 120 exceeds it (the atomic modeset is rejected with EINVAL and DP-9 falls back
  to 60); 144 + 120 fits and keeps DP-9 at 120. The Omarchy monitor panel's saved state
  (`~/.local/state/omarchy/monitors/settings`) has the same modes.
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
  there), legacy dictation keys (only when dictation is installed). EVE theme overrides:
  `SUPER + TAB` rebinds from "Next workspace" to `omarchy-shell -q shell summon
  nunix.eveoverview '{"advance":true}'` (frosted Photon Overview switcher), and free
  `SUPER + ALT + <letter>` shortcuts open theme tools without touching Omarchy defaults:
  `O` Overview, `J` Local [Jita] chat (`eve-chat` toggles the chat stack on/off),
  `M` Star Map, `E` EVE UX settings. `SUPER + SHIFT + TAB` remains previous-workspace.
- `hypr/input.lua`: Mac-like touchpad (natural scroll, clickfinger, 3-finger swipes).
- `omarchy/shell.json`: the live bar layout; dock pins Files (`folio`) and Brave
  (`brave-browser`) instead of Nautilus and Chromium. Carries the EVE UX plugins:
  `plugins` entries for `nunix.evedock` (`speedMode: net`), `nunix.eveoverview`,
  `nunix.evevoice`, `nunix.evetargets`, `nunix.evelocal`, `nunix.evestarmap` and
  `nunix.evesettings`; `disabledPlugins: ["omarchy.dock", "omarchy.notifications"]`
  (the stock plugins stay installed but off; `cloneSourceRestores` lets disabling
  `nunix.evelocal` restore `omarchy.notifications`). Shared EVE UX toggles live in
  `omarchy/eve-ux.json` (below).
- `omageeko/monitor-wake-kick`: the G9 drops an input after deep standby and can stay
  dark; `local/bin/omageeko-monitor-wake-kick` + the systemd user unit override
  (`.config/systemd/user/omageeko-monitor-wake-kick.service`, layer 04 copies both)
  cycle DPMS on reconnect. This user copy waits 2 s before re-enabling and verifies
  each output's dpmsStatus, retrying if Hyprland loses an enable during its connector
  rescan (the packaged `/usr/bin` version could leave DP-9 DPMS-off after standby).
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
  eight 4K telescope backgrounds (`backgrounds/`). Every background plays the
  same one-shot 4 s 4K blue warp tunnel intro
  (`backgrounds/intros/warp-tunnel.mp4`, H.264 High@5.1, Pexels 34188076
  excerpt, fade in/out; the eight `<background>.mp4` entries are symlinks to
  it) on theme switch and login. The background picker marks them LIVE and
  previews them via layer 03's `tree-40-live-background-picker.patch`. The
  earlier official ESA/Webb Stephan's Quintet pan intro is archived at
  `~/Work/eve-online-theme/originals/`.
- `omarchy/eve-ux.json` + `local/bin/eve-settings`: shared EVE UX settings
  (read by helpers, hooks and plugins, watched live by the settings/starmap
  overlays). Defaults: `voices.welcome=true`, `voices.shipComputer=false` (all
  non-welcome voice callouts off), `sounds.warpRumble/targetLockBeep/
  notificationChime=true`, `targets.enabled/brackets=true`.
  `eve-settings get|set|defaults`.
- `omarchy/hooks/theme-set.d/23-eve-welcome` + `omarchy/hooks/post-boot.d/50-eve-welcome`
  + `local/bin/eve-voice` (`local/bin/eve-welcome` wrapper) +
  `local/share/sounds/eve-online/*.wav`: ship-computer / Aura callouts and SFX.
  Voice lines generated with edge-tts (`en-US-AvaNeural`, rate -15%, pitch -5 Hz,
  comm band-pass/compressor): `welcome-captain.wav` plus `*-voice.wav` for warp,
  target, notification, lock, unlock. SFX synthesized locally: `warp-rumble.wav`,
  `target-lock-beep.wav`, `cyno-chime.wav`. `eve-voice <event>` mixes voice/SFX
  according to `eve-ux.json` (welcome voice by default; synthesized computer
  sounds on; other voices off). Theme-set/post-boot play `warp` then
  `welcome` after the warp intro settles; only on `eve-online`. CCP Aura voice is
  proprietary and not used.
- `omarchy/plugins/nunix.eveoverview/`: frosted Photon **Overview** overlay
  (`overlay` kind; `Super+Tab` / `Super+Alt+O`). `snapshot.sh` reads
  `hyprctl clients/workspaces/monitors` and `ps` CPU/RSS; tabs Windows /
  Workspaces / Recent table with columns Tab, Icon, Name, Workspace, Type,
  CPU/MEM; arrows/`j`/`k`, Tab/Shift+Tab switch tabs, Enter/Space focuses,
  right-click Focus / Minimize / Close, Esc closes; repeating `Super+Tab`
  advances selection. `keepLoaded: true`.
- `omarchy/plugins/nunix.evetargets/`: optional target-lock **angle brackets**
  around the focused window only (`service` kind; click-through overlay, cyan
  Photon corners + mid-edge ticks, subtle lock-on animation, hidden under
  fullscreen). Focus changes call `eve-voice target` (beep on by default; voice
  off by default). Settings `targets.enabled`/`targets.brackets` in
  `eve-ux.json`; `omarchy-shell nunix.evetargets toggle|set on|off|state`.
  Removed after feedback: target tag/badge and top-centre locked-target strip;
  its code/idea is parked at `~/Work/eve-online-theme/parked/locked-target-strip/`.
- `omarchy/plugins/nunix.evevoice/`: service that polls
  `omarchy-hyprland-session-locked` once a second (`eve-voice lock` / `unlock`)
  and listens to session D-Bus `org.freedesktop.Notifications.Notify` via
  `dbus-monitor` (`eve-voice notification`, debounced). `omarchy-shell
  nunix.evevoice test <event>` / `state` for testing.
- `local/bin/eve-chat` (Super+Alt+J): toggles the Local [Jita] chat stack
  on/off — shows notification history when hidden, dismisses on-screen cards
  when open (no more stacking a new replay per press).
- `omarchy/plugins/nunix.evestarmap/` + `local/bin/eve-btop`: **Star Map**
  overlay (`Super+Alt+M`) with three rounded/elliptical zoom levels:
  **0.0** an elliptical pie chart of screens whose slice sizes follow each
  screen's active-workspace count (border colours per screen, `0.0` hub),
  **1.0** workspaces as star systems on an orbit, **2.0** apps as a slow
  rotating solar system with one concentric ring per app/process (rotation
  pauses on hover / reduce motion). Wheel / `↑`/`↓` / `+`/`-` zoom, click a
  slice/system/star (or `←`/`→` + `Enter`) to drill/focus, breadcrumb +
  `Esc`/Backspace out/close. Hover an app star shows a process resource card:
  process comm/PID, process-tree proc and thread counts, tree CPU% and RSS / %
  RAM (from `ps` + `/proc` snapshot, not global metrics); right-click or `B`
  opens btop filtered to that process (`eve-btop` via `omarchy-launch-tui`).
- `omarchy/plugins/nunix.evesettings/`: compact **EVE UX settings** overlay
  (`Super+Alt+E`, 5-section rail: Interface, Target Locks, Local Chat, Ship
  Computer, Star Map). Toggles Welcome/Computer Voices/Warp Rumble/Target Beep/
  Notification Chime/Target Locks/Brackets through `eve-settings`; keybind
  cheat sheet; quick buttons for Overview / Local [Jita] chat toggle (`eve-chat`)
  / Star Map. Star Map description names the 0.0/1.0/2.0 zoom levels, pie/solar
  layout and btop right-click.
- `omarchy/plugins/nunix.evelocal/`: EVE Photon chat-style notification daemon —
  a configured clone of `omarchy.notifications` (`omarchy.clonedFrom` routes the
  `notifications` IPC target to it). Patched `Toast.qml` adds the
  `Local [Jita] / Corp / System` chat header, pilot count = open Hyprland
  windows (`Service.pilotCount`), unread count, and `MISSION COMPLETE` agent
  styling for update/reboot notifications; message/chat apps map to Corp.
  Dismiss/history/IPC behaviour stays upstream's.
- Eve Sans Neue font **reverted** to Omarchy defaults (JetBrainsMono Nerd Font /
  Liberation Sans): the font hook, `40-eve-online.conf` alias, `eve-font-install`
  helper and installed user fonts were removed. The 12 CCP OTFs remain only as
  an archive in `~/Work/eve-online-theme/fonts/` (not in the repo).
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

Manual after the install: fingerprint enrollment (`omarchy-setup-security-fingerprint`;
on a reinstall first `sles/tools/fprint-clear-storage --wipe`: the sensor keeps the
old prints), Bluetooth pairing (MX Master / MX Keys reconnect after sleep thanks to
the privacy timer).

SUSE InfraVPN: `home/.local/bin/suse-vpn` (bar widget `suse-vpn` in shell.json) plus the
NetworkManager-openvpn packages in `host.packages`. The secrets are not in the repo: download the
`.ovpn`, `SUSE_Trust_Root.crt` and `ta.key` together, then `suse-vpn setup ~/Downloads/*.ovpn`
(installs them into /etc/openvpn, imports the profile, adds the NetworkManager polkit rule).
