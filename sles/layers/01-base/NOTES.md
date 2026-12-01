# SLES layer 01 — notes

Status: **applied and verified 2026-11-13** (host packages in snapshot #5 → active #7).

- Host gets only `host.packages` (16 packages): terminal, Wayland helpers, jq/git/unzip,
  notify-send, gnome-keyring + secret-tool. Everything else of TW's layer 01 is userland or deferred.
- mise: release binary from GitHub verified against `SHASUMS256.txt` (no piped installer);
  15 base CLI tools from aqua/GitHub releases (prebuilt, nothing compiled).
- Fonts: `symbols-only-nerd-fonts`, `fontawesome-fonts` unpacked from SLES RPMs into
  `~/.local/share/fonts` inside the builder (`sles_payload`), never installed on the host.
- Browser: **Brave** (since 2026-11-15, the user's choice; Chromium before), Flathub `--user`
  (`com.brave.Browser`). `~/.local/bin/brave` + hidden `brave-browser.desktop` alias give
  Omarchy's names a target (web apps run the first word of the entry's Exec, which can't be
  `flatpak`). Layer 04 sets it as the default from the host profile file `browser` and creates
  `~/.config/brave-flags.conf` from Omarchy's chromium flags. The flags file and the userland tree
  (bundled extensions) reach the sandbox through `flatpak override --filesystem` only.
  Chromium works the same way when listed in `user-flatpaks`.

## Findings
- **Run 5: the browser never started.** `chromium-flags.conf` was symlinked into
  `~/.var/app/org.chromium.Chromium/config` *and* exposed with `--filesystem=xdg-config/...`.
  Flatpak 1.16 also mounts xdg-config paths into the per-app config dir, onto the symlink: bwrap
  failed ("Can't create file at …/chromium-flags.conf"), the launcher exited 1, so Super+Shift+B
  did nothing and `git`'s HTTPS device login couldn't open a page. The symlink is gone (removed on
  rerun); verify now starts each browser's sandbox (`flatpak run --command=true`).
- `cp -a --no-preserve=context` still copies the SELinux label (it's an xattr): fonts copied from
  a /tmp stage kept `user_tmp_t` when the layer ran alone. All stage copies use
  `--no-preserve=context,xattr` now (layers 01/03/04); `install.sh`'s final restorecon used to hide it.
- SLES's `gnome-themes-extras` is the GNOME 2 theme set (Darklooks, Unity, ...), not Arch's
  `gnome-themes-extra`. Not needed: GTK 3.24/4 have Adwaita-dark built in.
- SLES doesn't index file capabilities like `/usr/bin/secret-tool`: use package names.
- GitHub's anonymous API limit (60/h) is easily used up by mise; it shows as a flood of
  "no versions found" warnings for Omarchy's lazy agent tools and clears within the hour.

## Deferred (optional features, install when wanted)
ffmpeg (screen recording/transcode), qrencode/zbar/tesseract (QR/OCR), CJK fonts, udiskie,
fcitx5. Not in SLES: gpu-screen-recorder, yaru-icon-theme. With layer 03's overlay these
install through `omarchy pkg add` into the Tumbleweed box.

## 2026-11-13: autostart errors
- `udiskie` (Omarchy autostarts `udiskie --automount`) added to the host packages: it automounts
  through the host's udisks2 over the system bus, so it belongs on the host (SLES Backports 2.5.3).
- `herdr` (autostarted as `herdr server`) comes from mise (`aqua:herdrdev/herdr`, prebuilt) instead
  of an RPM build.

## 2026-11-14: terminal launch
- Super+Enter and the screensaver failed because SLES Backports' `xdg-terminal-exec` (20240120)
  predates `--dir`/`--print-id`: it passed them to foot, which rejected them. The host package is
  now removed (`host.remove`) and v0.14.4 lives in `~/.local/bin` (tag tarball, pinned SHA-256,
  version marker on line 2). The host copy had to go: `~/.local/bin` comes after `/usr/bin` on PATH.
- foot stays on the host as the fallback terminal; Ghostty (layer 03) is the default.
- `sles/overlay/share/pkgmap-sles.tsv` + `cmd:` targets: names the SLES layers provide (ghostty,
  xdg-terminal-exec, herdr, chromium) count as present when the command exists, so
  `omarchy-install-terminal ghostty` & co. don't install a second copy in the Tumbleweed box.

## 2026-11-14: phase split (install from scratch)
`--phase system` = `host.packages` + `host.remove` (snapshot); `--phase user` = xdg-terminal-exec,
mise, fonts, Flathub Chromium. The user part needs `flatpak` on the host: on a minimal install it
comes from layer 00, so it runs after the reboot (`sles/install.sh` orders it).

## 2026-11-23: kit in userland (`kit-install.sh`)
- kit (mark3labs/kit) moved from a host RPM to mise: `github:mark3labs/kit`, pinned in
  `mise-tools.toml` (0.145.0). SLES 16.1's own `kit` is 0.107.0 and predates the extension API the
  tool needs; the OBS package (`home:mge1512:meteora/kit`, 0.141.0 for 16.1) has it, but as a root
  RPM it costs a snapshot + reboot per bump, and `opi` can only do exactly that. mise installs the
  same upstream release under `~/.local/share/mise`; a bump is an edit of the pin in
  `mise-tools.toml` plus a layer 01 user rerun (`mise up`/`mise upgrade` leave a pinned version
  alone, so `omageeko-update` will not change kit behind the user's back).
  A pre-0.141 host RPM still sits at `/usr/bin/kit` (SLES 0.107.0, or an OBS build from
  `opi kit`); `host.remove` drops it at the next layer 01 system run. Not urgent: mise's shims
  and command-wrappers come before `/usr/bin` on PATH.
  The earlier hand-written `~/.local/bin/kit` wrapper is gone; the mise wrapper replaces it.
- `kit-install.sh` deploys what the OBS `%install` would have put in `/usr/share/kit/extensions`:
  `mcp-table.go`, `preferred-models.go`, `presentation.go` (vendored byte-for-byte from the OBS
  source package 0.141.0 in `kit-extensions/`; `presentation.go` includes the colleague's
  `kit-presentation-enable-status-bar.diff`, which keeps the status bar). Flat files, not
  subdirectories: kit loads `*.go` and `<dir>/main.go`. The three files are unchanged between
  0.141 and 0.145 (checked), so the 0.141-vendored sources run on the pinned 0.145 binary;
  `sles/tools/kit-extensions` refreshes them and proves the result matches the OBS RPM.
- The mise wrapper (`~/.local/libexec/omageeko-sles/kit`, `[wrappers.kit]` with
  `{{env.HOME}}` — mise does not expand `~`/`$HOME` there) reads the Helmcode key per launch, so
  it never sits in a shell environment. It also exports `KIT_OPT_PREFERRED_MODELS` from
  `~/.config/kit/preferred-models`, because `options:` in `~/.kit.yml` does not reach extension
  options on 0.141–0.145 (verified: env and an explicit `--config` do, the default config path
  does not). The list is derived from `~/.kit.yml` `customModels` (awk, no yaml dependency).
- `pkgmap-sles.tsv` gains `kit @cmd:kit`, so `omarchy pkg add kit` (or any Omarchy menu that maps
  an Arch name) counts the mise install as present instead of trying the Tumbleweed box.
- `SetUIVisibility` is last-writer-wins, not merged (verified): extensions load in directory
  order (`mcp-table`, `preferred-models`, `presentation`, `status-footer`) and each
  `SetUIVisibility` replaces all flags. `status-footer.go` runs last and sets `HideStatusBar`,
  so it always wins there; the colleague's patch matters only if `status-footer` is disabled.
  `mcp-table`'s `HideMCPStartupMessages` survives only because `presentation` sets it too.
- Refreshing the vendored files: `sles/tools/kit-extensions [version]` (default: the newest
  source version OBS publishes) downloads the source tarball plus the diff, applies it, checks
  the bytes against the 16.1 binary RPM, and rewrites `kit-extensions/`. Then set the pin in
  `mise-tools.toml` and rerun layer 01 user.
