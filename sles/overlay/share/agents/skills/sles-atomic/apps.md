# Apps: where software goes (userland first)

The host root is read-only and changes only with a reboot, so software goes to the first place
in this list that fits. `omarchy pkg add <arch-name>` (and the Install menus) already follow it:
it reads Omarchy's Arch names, translates them through `~/.local/share/omageeko/pkgmap.tsv` and
the SLES overrides `pkgmap-sles.tsv`, and installs into userland only.

| # | Where | For | How |
|---|---|---|---|
| 1 | **Already on the host** (the layers) | the desktop stack, drivers, daemons, and the 4.6 desktop apps (qtengine, omarchy-screensaver, omaview, plain, the local-model apps) | nothing: `rpm -q <pkg>`; `pkgmap-sles.tsv` marks what the layers provide (`@cmd:`) |
| 2 | **mise** | CLI tools, language runtimes, agent CLIs (claude, codex, gh…, kit) | `mise use -g <tool>`; Omarchy's own list is `~/.config/mise/conf.d/omarchy-tools.toml` (lazy installs) |
| 3 | **Flathub `--user`** | GUI apps | `flatpak install --user flathub <app-id>`; browsers also need Omarchy's command + desktop id (see below) |
| 4 | **Tumbleweed box** (`omageeko-tw`) | anything packaged for openSUSE, incl. vendor repos (Chrome, VS Code, 1Password…) | `omageeko-twbox install <tw-name>`; exports launchers and commands the host lacks |
| 5 | **Arch box** | Omarchy's Arch-only builds | `omageeko-box install <pkg>` |
| 6 | **podman** (rootless) | services, databases, dev stacks | `podman run …`, quadlets in `~/.config/containers/systemd/` |
| 7 | **The host** | only what needs the kernel, PAM, udev, systemd system units, or the greeter | a layer in the checkout (`sles/layers/*/host.packages`, or the profile's `host.packages` for one machine), then the layer's `install.sh` → one snapshot → reboot |

## Rules of thumb

- Same tool in two places shadows itself in `PATH`: check `command -v` / `type -a` first.
- A Flathub browser needs what layer 01 sets up for Brave: a `~/.local/bin/<cmd>` shim (Omarchy runs
  the first word of the desktop entry's Exec), a hidden alias under Omarchy's desktop id, and the
  flags file exposed with `flatpak override --filesystem=xdg-config/<flags>:ro` (never a symlink
  into `~/.var/app`: bwrap fails). Default browser: the host profile's `browser` file (layer 04).
- **Box apps that must survive a reinstall** go into the box manifest (layer 06: `sles/hosts/<profile>/distrobox.ini`,
  `additional_packages`, vendor repos as idempotent `pre_init_hooks`, `/opt` commands as `exported_bins`);
  layer 06 creates the boxes, installs through `omageeko-box`/`omageeko-twbox`, and starts every box at
  login (`omageeko-box@<name>.service`). A plain `omageeko-box install` is lost with the box.
- Box-exported apps keep their Name clean and show the container only in the launcher subtitle,
  marked with distrobox's 📦 prompt emoji (`GenericName=AI Coding Agent · 📦 omageeko-tw`, not
  `OpenCode (on omageeko-tw)`); a colliding name is overridden in
  `~/.local/share/omageeko/desktop-names.tsv`. In the Omarchy menu's search results the parent
  path is replaced by `📦 <box> - Apps` for distrobox-exported apps (tree-30 menu patch).
- Remove what `omarchy pkg add` installed with `omarchy pkg drop` (it never touches the host).
- Need a host package durably? Add it to the right layer's list in the checkout, run that layer,
  tell the user a reboot activates it. Don't run `transactional-update pkg install` ad hoc.
- **`opi` is not the way in.** It only knows `sudo zypper in`, i.e. a root snapshot and reboot for
  every package, and its OBS search picks home projects by name. A CLI tool from OBS is an RPM for
  the mutable Tumbleweed box (`omageeko-twbox`), which is also where `opi` belongs; on the host it
  would be a snapshot per update. Only a package that needs the kernel/PAM/udev/greeter belongs in
  a layer. Example: kit lives in mise (`github:mark3labs/kit`), not as the OBS `kit` RPM, even
  though OBS publishes one for 16.1.
