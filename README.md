# Zenbook Duo 2024 (UX8406MA) on CachyOS + KDE Plasma 6

KDE/Wayland port of [alesya-h/zenbook-duo-2024-ux8406ma-linux](https://github.com/alesya-h/zenbook-duo-2024-ux8406ma-linux), which is GNOME-glued in three places: `gnome-monitor-config` for screen management, dconf/Mutter for tablet mapping, and a Mutter-coordinate rotation pipeline. This port swaps all of that for KWin equivalents and keeps the DE-agnostic parts (brightness sync, battery limiter, keyboard backlight) with a cleaner privilege model.

## What changed vs upstream

| Upstream (GNOME) | This port (KDE Plasma 6) |
|---|---|
| `gnome-monitor-config set -LpM eDP-1 ...` | `kscreen-doctor output.eDP-1.enable/.mode/.scale/.position/.priority` |
| dconf tablet mapping + patched Mutter | `kwinrc [Libinput][vid][pid][name] OutputName` + `qdbus org.kde.KWin reconfigure`. No compositor patch needed; the libwacom `elan-425a/425b` descriptors are merged upstream and already ship in Arch's `libwacom`. |
| Hardcoded `y_offset=1030` | Computed live from `kscreen-doctor -j` (logical height of eDP-1 = mode height / scale), so it survives scale changes |
| `NOPASSWD sudo /usr/bin/env` (full sudo bypass) | Root-owned systemd system units for brightness/battery; udev `uaccess` tag for the keyboard-backlight USB endpoint. No sudoers edits. |
| Manual "run at session start" | systemd user units bound to `graphical-session.target` |
| Backlight node hardcoded `card1-eDP-2-backlight` | Auto-detected from `/sys/class/backlight` (card enumeration varies boot to boot) |

## Install

```bash
./install.sh
```

Then add the kernel parameter (see Known Issues #2) and reboot.

## Commands

```
duo top | bottom | both        # layouts
duo left-up | right-up         # portrait, panels side by side
duo toggle                     # top <-> both
duo status                     # per-panel state
duo set-tablet-mapping         # touch/pen -> correct panel
duo toggle-bottom-touch        # palm rejection while using pen
duo bat-limit [pct]            # charge limit (default 80)
duo set-kb-backlight <0-3>     # detachable keyboard backlight
```

Auto behavior after install: detach keyboard → both panels on; dock keyboard → bottom panel off; rotate device → layout follows accelerometer; external monitor connected → internal auto-management pauses.

## Known issues on this machine (researched July 2026)

1. **CachyOS installer black-screens on this laptop.** Confirmed firsthand report (XDA, Feb 2026): the live ISO hangs on a black screen after image init, believed to be the Intel Arc (Meteor Lake) display path. Fix: pick the **safe/nomodeset boot option** in the ISO menu, install, then boot the installed system normally — the installed CachyOS kernel is fine. Do NOT leave nomodeset on the installed system.

2. **OLED flicker / PSR.** Panel Self Refresh causes visible flicker on these OLEDs (per the asusctl UX8406 umbrella issue this manifests on Windows too). Add `i915.enable_psr=0`. On CachyOS with systemd-boot: append it to `LINUX_OPTIONS` in `/etc/sdboot-manage.conf`, then `sudo sdboot-manage gen`. (GRUB installs: `GRUB_CMDLINE_LINUX_DEFAULT` + `grub-mkconfig`.)

3. **Bottom screen kernel regression (historical).** eDP-2 broke for the whole 6.9 kernel line (Arch packaging issue #72). Fixed upstream long ago; CachyOS ships current kernels so you're clear — but it's the reason old threads say "second screen dead on Arch." If you ever pin an old kernel, don't pin 6.9.x.

4. **Webcam (Intel IPU6 MIPI).** The perennial Meteor Lake pain point. It is not a UVC device; it needs the libcamera/PipeWire path and works only in apps that consume PipeWire cameras (Firefox, recent Chromium). Install `libcamera` and the PipeWire camera plugin; expect it to be the flakiest part of the machine. If it doesn't enumerate, that's the known IPU6 sensor/driver lottery, not your config.

5. **Detachable keyboard.** Works as a normal USB keyboard when docked and Bluetooth when detached. Early function-key/hotkey handling needed hid-asus/asus-wmi patches (asusctl issue #25); those landed. Attach/detach detection here uses the USB ID `0b05:1b2c`, same as upstream.

6. **Thermal/platform profiles.** UX8406 uses the "lite" throttle policy WMI device (0x00110019) — support was patched into asus-wmi; `power-profiles-daemon` exposes quiet/balanced/performance in the Plasma battery widget. If profiles don't show, check `platform_profile` in `/sys/firmware/acpi/`.

7. **Battery.** 75 Wh feeding two 3K 120 Hz OLEDs and an H-series Meteor Lake — dual-screen battery life is bad by design, on any OS. The charge limiter (default 80%) at least protects longevity. Drop both panels to 60 Hz when unplugged if you care: `DUO_MODE=2880x1800@60 duo both`.

8. **Fingerprint reader.** Hit-or-miss on ASUS ELAN/FocalTech sensors; check `fprintd-enroll` and don't be surprised if unsupported. Not addressed by this port.

9. **Suspend.** s2idle works; occasionally the bottom panel comes back wrong after resume. The watch-displays loop re-asserts on the next USB event; `duo set-displays` fixes it instantly by hand. `duo-resume.service` re-applies the charge limit (sysfs value can reset).

10. **Color.** The upstream repo's ICC profiles are installed to `~/.local/share/icc`; apply per-panel in System Settings → Display & Monitor → Color Profile.

## Files

```
duo                                  main script (KDE port)
bk.py                                keyboard backlight (unchanged from upstream)
install.sh                           installer
systemd/duo-brightness-sync.service  system: bottom panel follows top brightness
systemd/duo-bat-limit.service        system: charge limit at boot
systemd/duo-resume.service           system: re-apply limit after resume
systemd/duo-watch-displays.service   user: keyboard attach/detach -> layout
systemd/duo-watch-rotation.service   user: accelerometer -> layout
udev/99-zenbook-duo.rules            kb-backlight USB access, backlight perms
icc_color_profiles/                  from upstream repo
```

License: BSD-2-Clause, same as upstream. Credit: alesya-h for the original, hacker1024 et al. for the kernel-side work tracked in the asusctl umbrella issue.

## Test suite

`test/run-tests.sh` runs all five features against a mocked KDE/sysfs environment (fake `kscreen-doctor` emitting the real KScreen JSON schema, fake `lsusb`/`gdbus`/`monitor-sensor`, fake backlight/battery sysfs). 23 assertions covering: brightness copy + scaled ranges + watch loop, battery limit default/custom, all four ELAN touch/stylus devices mapped to the right panels (keyboard excluded), docked/undocked layouts, y-offset from KScreen logical size with old-kscreen fallback, external-monitor no-touch guard, toggle both directions, left-up/right-up portrait offsets, undefined-orientation fallback, and the full monitor-sensor rotation pipeline. What it can't verify from a container: real panel EDID behavior, actual KWin acceptance of the kwinrc mapping, and sensor hardware — first-boot checklist below.

## First-boot verification on the real machine

```bash
kscreen-doctor -o                      # confirm outputs are named eDP-1/eDP-2
duo status                             # parses your real kscreen JSON
duo both && duo top && duo both        # layouts apply, no gap at the seam
duo bat-limit 80 && cat /sys/class/power_supply/BAT0/charge_control_end_threshold
sudo systemctl status duo-brightness-sync   # then move brightness slider, watch bottom follow
duo set-tablet-mapping                 # then touch each panel: cursor lands on same panel
monitor-sensor --accel                 # confirm iio-sensor-proxy sees the accelerometer
```
If your unit's panels enumerate reversed (eDP-1/eDP-2 swapped — seen on some multi-GPU laptops, unlikely here), the fix is swapping the two output names at the top of each layout block.

## Source-validated assumptions (against KDE's actual code, July 2026)

Context7 has no KScreen/KWin corpus, so validation was done against the upstream source (KDE GitHub mirrors), which is the documentation of record:

- `kscreen-doctor` grammar (`libkscreen/src/doctor/doctor.cpp`): `output.<q>.enable|disable`, `.mode.<WxH@Hz>`, `.position.x,y`, `.scale.<f>`, `.priority.<n>`, `.rotation.<none|normal|left|right|inverted|flipped*>`. Mode strings match against `WxH@round(refreshRate)`, so `2880x1800@120` matches the panel's real 119.999 Hz.
- `-j` JSON schema (`configserializer.cpp`): `.outputs[]` with `name`, `enabled`, `connected`, `currentModeId`, `scale`, `rotation` (int), `pos`, `size`, `modes[].{id,name,size,refreshRate}`.
- **Gotcha found and fixed during validation:** on the Wayland backend (`waylandoutputdevice.cpp`), the JSON `.size` field is the NATIVE mode resolution (transposed when rotated), not the logical size. The y-offset is therefore always computed as `round(mode height / scale)`, never read from `.size`.
- KWin touch/pen mapping (`kwin/src/backends/libinput/connection.cpp:715`): per-device config group is literally `[Libinput][vendor decimal][product decimal][device name]`; `OutputName` and `Enabled` are real keys (`device.cpp` config table). Hence `[Libinput][1267][16987][ELAN...425B] OutputName=eDP-1`.
