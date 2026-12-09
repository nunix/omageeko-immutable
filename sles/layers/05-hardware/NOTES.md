# SLES layer 05 — notes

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
