# Host profiles

`sles/hosts/<name>/` is the only machine-specific part of an otherwise identical install. Layers
00-03 never read it; layers 04 and 05 do:

| File | Applied by | Kind |
|---|---|---|
| `home/…` | layer 04 | copied into `$HOME` with `install`; a differing target is first saved as `<file>.bak.<epoch>` |
| `theme`, `terminal`, `browser` | layer 04 | one word each: `omarchy-theme-set`, the default terminal, Omarchy's name for the browser |
| `host.packages` | layer 05, system (one snapshot) | host RPMs that machine's hardware needs; also switches on the fingerprint greeter branch |
| `etc/…` | layer 05, system (one transaction) | host `/etc` files for that machine's hardware (e.g. `etc/modprobe.d/omarchy-toprow.conf`); `verify` checks they match |
| `README.md` | humans and agents | what this profile assumes and why |

Selection (`sles/install.sh`): `--profile <name>` > `$OMAGEEKO_HOST_PROFILE` > the machine's
`/sys/class/dmi/id/product_name` > `kvm-guest`. A DMI name with no directory falls back to
`kvm-guest` silently; an unknown `--profile` stops the run. Names resolve in `$OMAGEEKO_HOSTS_DIR`
first, then here (see *Profiles outside this repo* at the end).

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

## Profiles outside this repo

Profiles are data, not code: `OMAGEEKO_HOSTS_DIR` points the whole run at another root, so a family of
machines can keep its profiles where they belong, and this repo keeps `layers/`, `lib/`, `overlay/`,
`packages/` and the generic `kvm-guest` fallback.

```bash
git clone https://github.com/nunix/omageeko-profiles.git ~/omageeko-profiles
OMAGEEKO_HOSTS_DIR=~/omageeko-profiles/profiles sles/install.sh --unattended
```

Resolution (`sles/lib/common.sh`: `profile_dir`): `$OMAGEEKO_HOSTS_DIR` first, then this repo's
`sles/hosts/`. The built-in directory stays on the search path on purpose — `kvm-guest` and the
reference profiles live here — so an external root only holds the profiles it adds. The variable is
inherited by the resume unit (`omageeko-sles-resume.service` sets `OMAGEEKO_HOSTS_DIR`), so the user
phase after the reboot still finds the profile.

The example is [`nunix/omageeko-profiles`](https://github.com/nunix/omageeko-profiles): the same
directory shape as `sles/hosts/<name>/`, a `_template` to copy, a `check.sh` mirroring layer 04/05's
rules (the one-word `theme`/`terminal`/`browser` values, `host.packages` format, `home/` top-level
entries) and a worked T2-Mac profile whose README records the prerequisites a profile cannot carry
(kernel, `/etc/dracut.conf.d`, `/etc/modprobe.d`, firmware blobs).

A profile from anywhere else is still just a directory: clone it into `sles/hosts/<name>/` if you
would rather not export the variable, and review it like code either way — its `host.packages` land
in a root snapshot.
