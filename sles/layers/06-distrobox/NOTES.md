# SLES layer 06 — notes

Status: **applied and verified 2026-12-01** on 21K6S0A00C (both boxes existed; layer adopted them).

- One manifest, distrobox assemble format: `sles/hosts/<profile>/distrobox.ini` replaces the layer's
  `distrobox.ini` (base: the Arch box with the image-picker thumbnailers + H.264 ffmpeg, an empty
  Tumbleweed box). Missing boxes are created with `distrobox assemble create --name <box>`; existing
  boxes are never replaced (assemble skips them too).
- `additional_packages` go through `omageeko-box` / `omageeko-twbox install` after creation, so the
  helpers export and record them like any `omarchy pkg add`. Side effect: zypper/pacman install also
  **upgrades** an installed package to the newest version in the box's repos.
- `pre_init_hooks` run as root at creation (distrobox runs them before installing packages) and on
  every layer run in existing boxes, so they must be idempotent (`zypper lr <alias> || addrepo ...`).
- `exported_bins`: commands outside the packages' `/usr/bin` (Rancher Desktop's `/opt/.../bin`);
  exported when `~/.local/bin/<name>` is missing.
- Autostart: user unit template `omageeko-box@.service` (`distrobox enter -- true`, returns once
  distrobox's init is done; `podman stop` at logout). `DefaultDependencies=no`, else default.target
  and with it user@.service, i.e. the login, would wait for the box. Not a quadlet: a quadlet owns
  the container's definition and would fight distrobox's own `podman create`.
- Why the layer exists: the image picker (Super+Ctrl+Space) showed nothing because `vipsthumbnail`
  and `ffmpegthumbnailer` were missing (every thumbnail failed, every row dropped). It also found the
  helpers' stdin bug: `distrobox enter` inside the export loops swallowed the file list, so only a
  package's first command was exported (fixed in both helpers: `in_box ... </dev/null`).
- Not reproduced: hand-written host wrappers (`~/.local/bin/kubectl`, `sdl-freerdp` built from source
  in the TW box, `bv-ffmpeg`), listed in the 21K6S0A00C manifest's comments.
- 2026-12-18: `opencode-desktop` 2.6.0 (OBS request 1406967, still in review for Factory) went into
  `omageeko-tw` from the host profile's `additional_packages`, with `opencode` explicitly (the helper
  uses `--no-recommends`; the box CLI runs the desktop client's server and does not shadow the host
  mise CLI). Two surprises: `zypper addrepo --refresh --gpg-auto-import-keys` still stops at the key
  prompt under `--non-interactive` in this zypper, so the hook imports the key with `rpm --import`
  first (as `omageeko-twbox repo_enable` does); and the published devel:tools Tumbleweed repo has
  no `opencode-desktop` RPM (its `opencode` 2.6.0 also needs `opentui 0.9.18`, not in Tumbleweed),
  so the hook adds devel:tools **Slowroll** (same 2.6.0 build, priority 110) as a stopgap. Drop that
  repo/hook once Factory ships the package; the box's `opencode` stays at OSS 2.5.1 for now.
- 2026-12-18 (launcher metadata): both box helpers now export with `--export-label none` and
  relabel through `sles/overlay/share/lib/box-desktop.sh`: clean `Name`, box only in `GenericName`
  (`AI Coding Agent · 📦 omageeko-tw`, distrobox's own 📦 prompt emoji; no GenericName → `📦 omageeko-tw`)
  instead of distrobox's ` (on <box>)` on both.
  `sles/overlay/share/desktop-names.tsv` renames colliding entries: `opencode-desktop` →
  `OpenCode Desktop` (Omarchy's `omarchy-agent-opencode.desktop` is already "OpenCode", and its
  own menu calls the client "OpenCode Desktop"). `omageeko-box` lives in the omageeko submodule;
  the SLES overlay carries a copy with the same change so it deploys without rebuilding the RPM
  (sync the diff back upstream). Re-ran layer 03 user to deploy; existing exports were refreshed
  by re-running `omageeko-twbox install` on the packages with desktop entries.
- 2026-12-18 (launcher search subtitle): the Omarchy menu shows an app row's *parent path* ("Apps")
  as its subtitle when searching, not GenericName. Patch `tree-30-menu-distrobox-app-detail.patch`
  (Menu.qml) detects `distrobox-enter -n <box>` in the entry's command and renders the search
  subtitle as `📦 omageeko-tw - Apps`; other apps keep `Apps`. Needs `omarchy-restart-shell` to load
  (verified in the live menu search for "open").
