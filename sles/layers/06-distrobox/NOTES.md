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
