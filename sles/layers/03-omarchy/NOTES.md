# SLES layer 03 — notes (option B: Omarchy in userland)

Status: **applied and verified 2026-11-13**.

## How
- The TW `omageeko` spec builds in the SLES builder (noarch). Its RPMs are **not installed**:
  `rpm_payload` unpacks omageeko, omageeko-settings, omageeko-session and the two font RPMs,
  and `deploy_omarchy_tree`/`deploy_user_integration` (sles/lib/userland.sh) map them:

  | Packaged | Userland |
  |---|---|
  | /usr/share/omarchy, /usr/bin/omarchy-* | ~/.local/share/omarchy (`OMARCHY_PATH`), real files in bin/ |
  | /usr/share/omageeko, /etc/skel | ~/.local/share/omageeko (+ skel/ for layer 04) |
  | /usr/lib/systemd/user, /etc/systemd/user | ~/.config/systemd/user |
  | /usr/share/uwsm/env.d | ~/.config/uwsm/env.d (uwsm reads it) |
  | /etc/mise/conf.d, fontconfig, /etc/xkb, fastfetch | ~/.config/... |
  | fonts, icons, mimeapps.list, xdg-terminal-exec list | ~/.local/share/... |

- `rewrite_paths`: `/usr/share/omarchy` (not `omarchy-platform`), `/usr/share/omageeko` and
  `/usr/bin/om{archy,ageeko}-*` → the userland paths. That also turns upstream's dev-mode checks
  (`!= /usr/share/omarchy`) into "packaged" checks, which is right: the tree is an install,
  not a git checkout. `env-bootstrap` is then patched to always prepend `$OMARCHY_PATH/bin`.
- `omarchy-security-functions` trusts `$OMARCHY_PATH/bin/<cmd>` when it is a real file, so bin/
  must not hold the RPM's symlinks to /usr/bin.
- Host: `omageeko-sles` RPM only (`packages/omageeko-sles`): the SDDM session entry and
  `/etc/pam.d/omarchy-lock-password` (upstream's stack with `common-account`).
- `sles/overlay/` is laid over the tree: SLES `omarchy-pkg-add`/`-drop` + `pkg.sh` (Tumbleweed
  names → `omageeko-twbox` distrobox, Flathub `--user`, Arch box; never the host),
  `omageeko-twbox`, and `omageeko-update` (transactional-update + SLES layers + mise/Flathub/boxes).
- Rerun = redeploy when the RPMs, the overlay or userland.sh changed. No snapshot, no reboot.

## Deliberately not shipped
- Upstream's `/etc/sudoers.d/omarchy-*`: they grant password-less root to `/usr/bin/omarchy-*`;
  with the commands in a user-writable directory that would be root for any user process.
  The affected menu actions (DNS presets, locale generation, browser theme colour, timezone)
  ask for sudo instead.
- `/etc/profile.d/omarchy.sh`: ~/.bashrc and the uwsm env.d cover shells and the session.

## Known gaps
- Root helpers that pin `PATH=/usr/share/omarchy/bin:...` (omarchy-apply-lock, -provision-hardware)
  now point at the user tree; they run as root via sudo only when the user starts them.
- `PACKAGED_PATH=/usr/bin/omarchy-*` self-checks (dns, theme-set-browser-policy, factory reset)
  compare against the user path now; factory reset / boot entries are TW (sdbootutil) code and
  don't apply to SLES (GRUB2 + snapper).

## Backports from upstream edge (sles/overlay/patches)
- `tree-10-files-replaces-nautilus.patch` (795dfb2 + 744e233) and `config-10-...` switch the file
  manager to Files ahead of upstream.lock. Rebased on ac2690c: system.lua and the Dropbox panel had
  moved; the retroarch hunk is left out (omageeko stubs that command). The user part of the
  upstream migration (mimeapps.list, dock pin) runs in layer 04. Drop both when upstream.lock
  contains 795dfb2.
- The SLES host has no `patch`; `apply_patch` runs it in the builder container.

## Ghostty (userland bundle, default terminal)
- Rex (Superlogical) was the first choice: its official Linux download is server-only (closed-source
  GUI clients are macOS/iOS/Windows; Linux app "coming soon"). On 2026-12-18 the community Linux
  client **Rex Rune** (`shuv1337/rex-rune`, MIT) was installed in userland on host 21K6S0A00C:
  signed user installer to `~/.local/bin/rex-rune` (v0.23.0; glibc 2.40 on SLES 16.1), attaches to
  the official `rex` server 1.0.1. It was not made the default terminal (Ghostty stays).
- Ghostty publishes official binaries for macOS only; on Linux distros build it. `packages/ghostty`
  builds the 1.3.1 release with official Zig 0.15.2 (SLES has 0.12), dependencies fetched by zig
  (hash-verified) and linked statically. The pool `ghostty` factory branch was still at 1.1.3.
- Never installed: unpacked to `~/.local/opt/ghostty`. Its one missing runtime library,
  libadwaita, comes unpacked from the SLES package into `lib/`, found via RPATH
  (`patchelf --set-rpath '$ORIGIN/../lib'` in the builder), so shells don't inherit an
  LD_LIBRARY_PATH. Desktop entry, D-Bus activation, user unit, icons and `~/.terminfo` point at it.
- SLES ships `tic` in ncurses-devel (not ncurses-utils).
- Selected in layer 04 from the host profile (`sles/hosts/kvm-guest/terminal`).

## 2026-11-14: phase split (install from scratch)
`--phase system` = prepare.sh, builds, `omageeko-sles` (snapshot); `--phase user` = deploy the
userland tree and the Ghostty bundle from the RPMs already in the local repo (no build).
- Fixed 2026-11-14: the Ghostty deploy stamp shared the name `03-ghostty` with the build stamp
  `build_lock` writes for the `ghostty` entry, so each overwrote the other and Ghostty rebuilt on
  every run. The deploy stamp is now `03-ghostty-deployed`.

## 2026-12-16: Omarchy 4.6 port (repo side; not deployed yet)
Submodule `5fc36d0` (v4.5.0) -> `7bbbad9` (v4.6.0, upstream `1b37ae9`). What changed here and
why, before any host snapshot or userland redeploy:
- **Login stack stays SDDM (D-1).** Upstream 4.6 deleted `default/sddm/*` and ships greetd +
  `default/splash` instead. The vendored theme in `packages/omageeko-sles/sddm/` is now a frozen
  copy (no upstream file to compare against); `verify.sh` checks the install and the fingerprint
  patch instead. `omarchy-theme-set-splash` is an overlay no-op (GRUB2 + Plymouth + SDDM have
  nothing to write on the ESP) and `omarchy-update-boot-splash` already exits 0 without the
  omarchy-splash mkinitcpio hook. `omarchy-system-login` is upstream's greetd writer; no caller
  runs it here (`provision-owner` and factory reset are stubbed), so it is left as-is.
- **Files replaces Nautilus is upstream now.** Dropped `tree-10-files-replaces-nautilus.patch`
  and its `config-10` skel patch; 4.6 already points `inode/directory` at `folio.desktop`.
  `tree-20-provision-browser-from-profile.patch` is rebased on 4.6 (`xdg-settings` became
  `xdg-mime`). The layer 04 user fix for old `mimeapps.list`/dock pins stays.
- **Migrations.** 4.6 ships 30+ migrations and their decisions in the omageeko RPM
  (`~/.local/share/omageeko/migrations.tsv`). The Arch-only ones do not self-guard and kill the
  queue (micro hit this on 2026-12-16), so the SLES overlay now replaces `omarchy-migrate` with
  the gated version and reads `migrations-sles.tsv` first: only two SLES differences for now
  (Papers → twbox; no FaceTime HD/T2), everything else falls back to the shared decisions.
  `omageeko-update` runs `omarchy-migrate` after the layer deploys and lists pending ones in
  `--check`.
- **Package management.** `omarchy-pkg-add` takes the 4.6 deferred-queue semantics
  (`OMARCHY_PKG_DEFER`/`OMARCHY_PKG_QUEUE_FILE`) and `pkg.sh` learns the `mise:` target; the two
  4.6 theme-media packages map to `@none` (their media ships in the omageeko tree).
- **New desktop apps (layer 02 host RPMs).** qtengine, omarchy-screensaver, omaview, plain and the
  local-model apps (omarchy-local-ai, fantasi, flowtunes). The screensaver spec is adapted to
  install at `/usr/lib/omarchy-screensaver/` (upstream execs that path; `%{_libdir}` is
  `/usr/lib64` here) and qtengine to require `kf6-extra-cmake-modules` (SLES name for ECM).
- **Theme media encode.** Upstream 4.6 now ships 17 intros/loops above H.264 Level 5.1 (Level
  6.0 or >36456 macroblocks) that libopenh264 cannot decode. The omageeko spec re-encodes them at
  build time with TW's Packman ffmpeg, but the SLES builder's ffmpeg lacks the native H.264
  decoder/libx264, so they arrived untouched. `theme-media-normalize.sh` now re-encodes any such
  files to Level 5.1 in the deployed tree using the Arch distrobox's ffmpeg (called by layer 03
  when the box already exists and by layer 06 after creating it). SLES's `libopenh264-8` is also
  the dummy `noopenh264` package; layer 02 now builds and installs the real OpenH264 2.6.0
  (`packages/openh264`) with the same soname so OWE's H.264 live backgrounds actually decode.
- **Hyprland stays 0.57.2.** Micro verified the 4.6 config against it; only the two 3-finger
  left/right default gestures need unsetting before the host profile's carousel (done in both
  `sles/hosts/*/home/.config/hypr/input.lua`).
- Next: build layers 02/03 (`--build-only`), one host snapshot + reboot, then layer 03 user and
  04 (no user reset: `user-provisioned` already exists) and a live check of SDDM, shell, theme,
  lock/screensaver, omaview/plain and `omarchy pkg add`.

## 2026-12-18: LIVE badge + animated previews in the background picker (backport)
- `tree-40-live-background-picker.patch` adds the local `~/Work/omarchy` branch
  `background-picker-live-preview` (PR #23504) onto the pinned v4.6.0 tree:
  `bin/omarchy-menu-images` now emits the live source video (sibling `loops/` or
  `intros/` file, or a direct video) and the cached animated preview as extra row
  columns (cache schema v5); `ImagePicker.qml`/`ImagePickerModel.js` show the
  `LIVE` badge and play a 640x360 3s animated WebP preview from
  `live-preview.sh` (mode 755 set in `userland.sh` because patch drops mode bits).
  `apply_patch` uses fuzz 0; the patch was generated against the exact files in
  the pinned `omageeko-4.6.0...1b37ae9` RPM (with `Util.notify` left out, as the
  pinned shell predates it). `verify.sh` checks the four files.
- The picker patch survives layer 03 redeploys; layer 03 user stamp includes
  `sles/overlay/` + `userland.sh`, so adding the patch triggers a redeploy.
