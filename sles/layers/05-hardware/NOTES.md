# SLES layer 05 — notes

## 2026-12-18: project host files under `etc/` from the profile
- Added `sles/hosts/<profile>/etc/` to the system phase (installed inside the transaction with
  a heredoc, skipped when `target_root`'s copy already matches; `verify.sh` checks equality).
- First use: profile `21K6S0A00C` ships `etc/modprobe.d/omarchy-toprow.conf` (`hid_apple
  fnmode=2`) for the external AULA-S75Pro Bluetooth keyboard. It presents as an Apple keyboard
  (`05AC:024F`), so `hid_apple` binds and its default `fnmode=3` (auto) remaps F1-F12 to Apple
  media keys. Live test: `echo 2 | sudo tee /sys/module/hid_apple/parameters/fnmode` works
  immediately; `hid_apple` is autoloaded on BT connect, not from initrd, so no boot-image rebuild
  is needed on SLES (GRUB2; `omarchy-boot-rebuild` has no backend anyway — use
  `omarchy-device-keyboard-toprow fnkeys --no-rebuild`).

## 2026-12-15: iPhone plugged in before layer 05 ran never tethers
- `usbmuxd.service` has no `[Install]` section: it cannot be enabled, it only starts
  from the udev rule on `ACTION=add` (which also writes `bConfigurationValue=0`).
  A phone plugged in before the packages landed, or before the snapshot booted,
  therefore never starts usbmuxd, stays in its PTP configuration and exposes no
  ipheth interface -- the 2026-11-16 "replug it" gotcha below, now handled in code:
  the user phase replays a udev `add` uevent for any connected iPhone (05ac:12a*)
  when the unit is present. Paired/tethered state itself still needs Personal
  Hotspot on, the phone unlocked and **Trust** (`idevicepair pair` if needed).
- Reproduced on the MicroOS sibling (MacBookPro16,2, same layer code): phone
  enumerated 05ac:12a8 in PTP config, `usbmuxd` missing entirely there -- see
  omageeko-micro layer 05 NOTES 2026-12-15, which also drops the SLES-only KMP
  reference that target had copied verbatim.

## 2026-12-09: Apple T2x4 headphones
- On `MacBookPro16,2`, the legacy `apple-t2.conf` profile tried to open a nonexistent
  `front:` PCM and left PipeWire with Dummy Output. The installed `apple-t2x4.conf`
  maps the speakers and jack to their actual PCM devices.
- With the correct profile the jack was recognized, but its playback PCM kept restarting.
  Prefilling 8192 frames at startup fixed playback. The WirePlumber rule applies that setting
  only to the T2 headphone sink, not the speakers. Layer 05 installs it for users whose
  driver reports `AppleT2x4` and whose system already provides `apple-t2x4.conf`.

## 2026-11-16: iPhone USB tethering
- SLES 16.1's kernel has `# CONFIG_USB_IPHETH is not set`: `ipheth` is in neither `kernel-default`
  nor `kernel-default-extra` (Tumbleweed has it in-kernel, so omageeko only adds the userland).
- `packages/ipheth` (layer 02, `local ipheth`): a KMP whose `%prep` copies
  `drivers/net/usb/ipheth.c` out of the `kernel-source` RPM, so the code is the shipped kernel's.
  Output `ipheth-kmp-default` with ksym() Requires and the Apple USB modalias; weak-modules2 keeps
  it across same-kABI kernel updates, `rebuild-on: kernel-default-devel` rebuilds it otherwise.
- Not signed. Fine with Secure Boot off (the ThinkPad); with it on, it needs a MOK key.
- `usbmuxd` (Backports) and `imobiledevice-tools` are installed on every bare-metal profile
  (`COMMON_PACKAGES`), like omageeko's `+usbmuxd`/`+imobiledevice-tools` extras.
- If the phone was plugged in before the snapshot booted, replug it so udev starts usbmuxd.
