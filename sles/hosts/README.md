# Host profiles

`sles/hosts/<name>/` is the only machine-specific part of an otherwise identical install. Layers
00-03 never read it; layers 04 and 05 do:

| File | Applied by | Kind |
|---|---|---|
| `home/…` | layer 04 | copied into `$HOME` with `install`; a differing target is first saved as `<file>.bak.<epoch>` |
| `theme`, `terminal`, `browser` | layer 04 | one word each: `omarchy-theme-set`, the default terminal, Omarchy's name for the browser |
| `host.packages` | layer 05, system (one snapshot) | host RPMs that machine's hardware needs; also switches on the fingerprint greeter branch |
| `README.md` | humans and agents | what this profile assumes and why |

Selection (`sles/install.sh`): `--profile <name>` > `$OMAGEEKO_HOST_PROFILE` > the machine's
`/sys/class/dmi/id/product_name` > `kvm-guest`. A DMI name with no directory falls back to
`kvm-guest` silently; an unknown `--profile` stops the run.

## What a profile is not

- **Not a way to choose the OS, the desktop or the session.** Those are layers 00-03, identical
  everywhere. Swapping profiles never changes what gets built.
- **Not portable preferences.** Some entries are hardware facts memorised in config syntax:
  connector and EDID descriptions, which kernel modules a Wi-Fi or fingerprint chip needs, whether
  a monitor needs a DPMS kick after standby. They are true for one machine.
- **Not a fallback for "the other laptop".** A wrong profile is not fatal — it is worse than the
  generic one, because it is confidently wrong (see below).

## Reusing a profile on another machine

Two different things that are easy to confuse:

1. **Omarchy from this repo on another laptop** — safe, no profile work required. With an unknown
   DMI name the machine gets `kvm-guest` (generic defaults, no `host.packages`, layer 05 only does
   its machine-independent part).
2. **That laptop pointed at *this* laptop's profile** (`--profile 21K6S0A00C`) — avoid. Real
   consequences, measured on the P14s profile:

| Profile item | Effect elsewhere |
|---|---|
| `hypr/monitors.lua` | `desc:Samsung …` rules go inert, but the `eDP-1` rule (position `320x1440`, `scale = 1`) matches most internal panels: UI at 1× instead of `"auto"`, panel at a strange offset |
| `host.packages`, `kernel-default-extra` | pulls unsupported modules and sets `allow_unsupported_modules 1` — a taint-policy relaxation for an ath11k chip the machine doesn't have |
| `host.packages`, `fprintd`/`libfprint` | adds a reader stack that may not exist |
| `host.packages`, virt/qemu stack | hundreds of MB for a choice that belongs to the other machine |
| `host.packages`, `fprintd-pam` + SDDM | **changes login behaviour**: layer 05 replaces `/etc/pam.d/sddm` with the fingerprint variant and enables `omageeko-greeter-fingerprint.service`; without a reader the greeter tries an auth method that cannot succeed before falling back to the password |
| `omageeko/monitor-wake-kick` | DPMS cycling on monitor reconnect, for a panel that doesn't need it |
| `hypr/bindings.lua`, `suse-vpn`, shell.json pins, plugins | dead keys / dead pins / SUSE-only tools; the bar layout does apply |

Rule of thumb: write a profile per machine — it is additive and cheap (three one-word files plus
what the hardware actually needs) — and never `--profile` someone else's.

## Hosting profiles outside this repo (considered, not done)

Nothing in the layers requires profiles to live here; `sles/hosts/` is a convention that
`install.sh` turns into `$OMAGEEKO_SLES/hosts/$profile`. If the family grows (several machines, or
other people's), profiles can move to a separate repo (`omageeko-hosts` and the like), a website
tarball, or a package, and be materialised as `sles/hosts/<name>/` before the install runs. What
this repo keeps regardless: `layers/`, `lib/`, `overlay/`, `packages/` and the generic `kvm-guest`
fallback.

Today `--profile` only resolves a *name* under `sles/hosts/`. Making external profiles first-class
would need two small changes, not a redesign:

- an `OMAGEEKO_HOSTS_DIR` (or `--profile-dir <path>`) that `sles/lib/common.sh` and the layers'
  `PROFILE_DIR`/`HOST_PACKAGES` lookups honour, defaulting to `sles/hosts`;
- a check that a profile directory is complete for its purpose (a `theme` with no
  `home/` is fine; `host.packages` without a `README.md` is a review flag), plus the same
  `verify.sh` coverage — external or not, a profile's packages land in a root snapshot.

Until then: a profile borrowed from elsewhere is cloned into `sles/hosts/<name>/` and reviewed like
code, because that is what it is.
