#!/bin/bash
# kit (mark3labs/kit), the AI coding agent harness, in userland.
# Sourced by sles/layers/01-base/install.sh (--phase user); not executable on its own. It
# uses the caller's log/warn helpers and $LAYER_DIR.
#
# Why userland: kit is a pure user CLI (no kernel module, PAM file, udev rule, systemd
# system unit or greeter), so nothing about it needs the immutable root. SLES 16.1 ships
# kit 0.107.0, which predates the extension API the vendored extensions below need
# (OnMCPToolsReady, RegisterToolRenderer). The OBS package home:mge1512:meteora/kit
# fixes that, but as a root RPM: every update is a snapshot plus reboot, and that is the
# one thing `opi` cannot do differently. Same upstream release, via mise instead:
# ~/.local/share/mise/installs/github-mark3labs-kit/<version>/kit, pinned in
# mise-tools.toml. mise never moves a pinned version; bumping it means editing the pin and
# rerunning this layer. No snapshot either way.
#
# What this installs, all inside $HOME:
#   mise-tools.toml:  "github:mark3labs/kit" + [wrappers.kit] (installed by install.sh)
#   ~/.local/libexec/omageeko-sles/kit                  the wrapper mise dispatches to
#   ~/.local/libexec/omageeko-sles/kit-preferred-models  derives the list below (awk)
#   ~/.config/kit/extensions/mcp-table.go                }
#   ~/.config/kit/extensions/preferred-models.go         } the three extensions the OBS
#   ~/.config/kit/extensions/presentation.go             } spec installs in /usr/share/kit
#   ~/.config/kit/preferred-models                      models for /preferred (cache)
#
# Why the wrapper: kit resolves the key for its "custom" provider from $CUSTOM_API_KEY
# (and the Helmcode provider from $HELMCODE_API_KEY). It must reach kit and nothing
# else, so the key stays out of the shell environment: the wrapper reads
# ~/helmcode.apikey per launch, exactly like the hand-written ~/.local/bin/kit did.
# mise dispatches `kit` to it (conf.d/omageeko-sles-base.toml); it also exports the
# preferred-model list as KIT_OPT_PREFERRED_MODELS, because `options:` in ~/.kit.yml
# does not reach extension options on this kit build (verified on 0.141/0.144/0.145).

KIT_WRAPPER_DIR="$HOME/.local/libexec/omageeko-sles"
KIT_EXT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/kit/extensions"

# The three extensions are vendored byte-for-byte from the OBS source package
# (home:mge1512:meteora/kit@0.141.0: mcp-table.go and preferred-models.go are upstream
# examples; presentation.go is upstream plus the colleague's
# kit-presentation-enable-status-bar.diff, which keeps the status bar). Copied under
# their own names, not subdirectories: kit loads *.go files in the directory and
# <dir>/main.go in subdirectories, and a flat directory keeps `kit extensions list`
# readable.
install_kit_extensions() {
  local src="$LAYER_DIR/kit-extensions" f
  mkdir -p "$KIT_EXT_DIR"
  for f in "$src"/*.go; do
    [[ -f $f ]] || continue
    cmp -s "$f" "$KIT_EXT_DIR/$(basename "$f")" || {
      install -Dm644 "$f" "$KIT_EXT_DIR/$(basename "$f")"
      log "kit extension: $(basename "$f")"
    }
  done
}

# kit-preferred-models: /preferred's list, every model in ~/.kit.yml's customModels block
# (the Helmcode models this machine can reach), in declaration order. One implementation,
# used by this layer and by the wrapper's cache refresh, so the two cannot drift. awk, not
# python: this runs on every kit launch when ~/.kit.yml is newer than the cache.
install_kit_preferred_helper() {
  local helper="$KIT_WRAPPER_DIR/kit-preferred-models" tmp
  mkdir -p "$KIT_WRAPPER_DIR"
  tmp=$(mktemp)
  cat > "$tmp" <<'SH'
#!/bin/sh
# omageeko-sles: print kit's /preferred list from ~/.kit.yml customModels.
# Output: "custom/a, custom/b". Prints nothing when there is no block (or no file).
set -eu
conf="${1:-$HOME/.kit.yml}"
[ -r "$conf" ] || exit 0
awk '
  /^customModels:[[:space:]]*$/ { inblock = 1; next }
  inblock && /^[^[:space:]#]/   { inblock = 0 }
  inblock && /^  [A-Za-z0-9._-]+:[[:space:]]*$/ {
    name = $1; sub(/:$/, "", name); printf "%scustom/%s", (n++ ? ", " : ""), name
  }
  END { if (n) print "" }
' "$conf"
SH
  cmp -s "$tmp" "$helper" || install -Dm755 "$tmp" "$helper"
  rm -f "$tmp"
}

# Write the cache the wrapper reads. Rerun when the list changes; ~/.kit.yml newer than the
# cache also refreshes it at launch (the wrapper), so adding a model needs no layer rerun.
install_kit_preferred_models() {
  local helper="$KIT_WRAPPER_DIR/kit-preferred-models" out="${XDG_CONFIG_HOME:-$HOME/.config}/kit/preferred-models" list tmp
  [[ -f $HOME/.kit.yml ]] || { warn "No ~/.kit.yml yet: /preferred has no models until it exists"; return 0; }
  list=$("$helper")
  [[ -n $list ]] || { warn "No customModels in ~/.kit.yml: /preferred has no models"; return 0; }
  mkdir -p "$(dirname "$out")"
  tmp=$(mktemp)
  printf '%s\n' "$list" > "$tmp"
  if ! cmp -s "$tmp" "$out"; then
    install -Dm644 "$tmp" "$out"
    log "kit preferred models: $list"
  fi
  rm -f "$tmp"
}

# The wrapper. /bin/sh, because it runs on every kit launch and must not depend on
# bash or on mise being found: mise dispatches to it from command-wrappers/bin, then
# `mise which kit` resolves the real binary (mise keeps the wrapper off PATH there, so
# `exec kit` finds the install, not the wrapper again). The fallbacks cover a launch
# from a shell whose PATH lacks mise: `type -P kit` is then the shim, which recurses,
# so ask mise directly with the known data dir before that.
install_kit_wrapper() {
  local wrapper="$KIT_WRAPPER_DIR/kit" tmp
  mkdir -p "$KIT_WRAPPER_DIR"
  tmp=$(mktemp)
  cat > "$tmp" <<'SH'
#!/bin/sh
# omageeko-sles: launch kit with the Helmcode key and the preferred-model list.
# Deployed by sles/layers/01-base (must survive `omarchy update`, which does not touch
# ~/.local/libexec). See kit-install.sh for why a wrapper exists at all.
set -eu

keyfile="$HOME/helmcode.apikey"
if [ -r "$keyfile" ]; then
  key=$(tr -d '[:space:]' < "$keyfile")
  # kit's "custom" provider (the Helmcode models in ~/.kit.yml customModels) reads
  # CUSTOM_API_KEY; the "helmcode" provider spells it HELMCODE_API_KEY. Both names,
  # one file, exported only to this process tree.
  [ -n "${CUSTOM_API_KEY:-}" ] || CUSTOM_API_KEY=$key
  [ -n "${HELMCODE_API_KEY:-}" ] || HELMCODE_API_KEY=$key
  export CUSTOM_API_KEY HELMCODE_API_KEY
fi

# Extension options do not read `options:` from ~/.kit.yml on kit 0.141+ (verified), so
# the preferred-models extension gets its list through KIT_OPT_<NAME>. The cache file is
# written by the layer; ~/.kit.yml newer than it (a model was added) rebuilds it first.
self_dir=$(dirname "$0")
conf="$HOME/.kit.yml"
pm="${XDG_CONFIG_HOME:-$HOME/.config}/kit/preferred-models"
if [ -z "${KIT_OPT_PREFERRED_MODELS:-}" ]; then
  if [ -r "$conf" ] && { [ ! -r "$pm" ] || [ "$conf" -nt "$pm" ]; }; then
    list=$("$self_dir/kit-preferred-models" 2>/dev/null || true)
    if [ -n "$list" ]; then
      mkdir -p "$(dirname "$pm")"
      printf '%s\n' "$list" > "$pm" 2>/dev/null || true
    fi
  fi
  if [ -r "$pm" ]; then
    KIT_OPT_PREFERRED_MODELS=$(tr -d '\n' < "$pm")
    export KIT_OPT_PREFERRED_MODELS
  fi
fi

real=
if command -v mise >/dev/null 2>&1; then
  real=$(mise which kit 2>/dev/null || true)
fi
if [ -z "$real" ]; then
  # mise not on PATH (e.g. a system unit): use its data dir directly, newest version last
  mise_root="${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}/installs"
  for candidate in "$mise_root"/github-mark3labs-kit/*/kit; do
    [ -x "$candidate" ] && real=$candidate
  done
fi
if [ -z "$real" ]; then
  real=$(command -v kit || true)
fi
[ -n "$real" ] || { echo "kit: no installed kit binary found (run: mise install github:mark3labs/kit)" >&2; exit 127; }
exec "$real" "$@"
SH
  if cmp -s "$tmp" "$wrapper"; then
    rm -f "$tmp"
    return 0
  fi
  install -Dm755 "$tmp" "$wrapper"
  rm -f "$tmp"
  log "kit wrapper: ${wrapper/#$HOME/\~}"
}

# Picking up exported changes (key, model list) needs no restart: both are read per
# kit launch. Report quietly; verify.sh is the one that fails when kit does not resolve.
kit_report() {
  local mise_bin="$HOME/.local/bin/mise" real version
  [[ -x $mise_bin ]] || mise_bin=mise
  real=$("$mise_bin" which kit 2>/dev/null || true)
  if [[ -n $real ]]; then
    version=$("$mise_bin" exec -- kit --version 2>/dev/null | awk '{print $3}')
    log "kit ${version:-?} (${real/#$HOME/\~})"
  else
    warn "kit is not installed: mise install github:mark3labs/kit"
  fi
  [[ -e $HOME/helmcode.apikey ]] || warn "No ~/helmcode.apikey: kit starts without the Helmcode key"
}

install_kit() {
  install_kit_extensions
  install_kit_preferred_helper
  install_kit_preferred_models
  install_kit_wrapper
  kit_report
}
