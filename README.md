# Zenbook Duo 2024 (UX8406MA) on CachyOS + KDE Plasma 6

KDE port of [alesya-h/zenbook-duo-2024-ux8406ma-linux](https://github.com/alesya-h/zenbook-duo-2024-ux8406ma-linux). Screen layouts use `kscreen-doctor` instead of `gnome-monitor-config`, tablet mapping is done through `kwinrc` instead of dconf/Mutter (no compositor patch needed, the libwacom descriptors ship in Arch's `libwacom`), and the vertical offset is computed from the current mode and scale instead of being hardcoded. Brightness sync and the battery limiter run as root-owned systemd units, so no sudoers changes.

## Install

```bash
git clone https://github.com/lucasd1as/zenbook-duo-2024-cachyos-kde
zenbook-duo-2024-cachyos-kde/duo-cachyos-kde/install.sh
```

Then reboot. The installer pulls dependencies, installs the scripts and services, and adds the `i915.enable_psr=0` kernel parameter (see notes below).

Defaults target the non-OLED 1080p model (1920x1200@60, scale 1). On the 3K OLED model, set `DUO_MODE=2880x1800@120` and `DUO_SCALE=1.75` — add both to `/etc/environment` so the watcher services pick them up too, then reboot (or prefix individual `duo` commands with them).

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

After install, detaching the keyboard turns on both panels, docking it turns off the bottom one, rotating the device switches layouts via the accelerometer, and plugging in an external monitor pauses the automatic management.

## Hardware status

| Feature | Status |
|---|---|
| Dual 14" touch panels (1920x1200@60 IPS or 2880x1800@120 OLED) | Managed by `duo` (layouts, rotation, brightness sync, ICC). Defaults assume the IPS model; OLED needs `DUO_MODE`/`DUO_SCALE` overrides and `i915.enable_psr=0` (installer adds it) |
| Touch + stylus (ASUS Pen 2.0) | Works; per-panel mapping via `duo set-tablet-mapping` (libwacom descriptors ship in Arch's `libwacom`) |
| Detachable keyboard | Works docked (USB) and detached — pair it once over Bluetooth in System Settings. Backlight via `duo set-kb-backlight`, docked only. Touchpad palm rejection via the shipped libinput quirk |
| Webcam (Intel IPU6 MIPI, not UVC) | Needs `libcamera` + PipeWire camera plugin (installer pulls both); PipeWire-camera apps only |
| Audio (Intel SOF, Harman Kardon speakers) | Works with `sof-firmware` (installer pulls it) |
| Wi-Fi 6E / Bluetooth (Intel AX211) | Works out of the box |
| Fn keys, keyboard hotkeys | Work out of the box (`asus-wmi` kernel driver) |
| Accelerometer / ambient light sensor | Exposed via `iio-sensor-proxy`; rotation automated by the watch-rotation service |
| Suspend (s2idle) | Works; see resume quirks in the notes below |
| Battery (75 Wh) | Charge limit via `duo bat-limit`, applied at boot and re-applied after resume |
| Fingerprint reader | Not present on this model; the IR face camera has no Linux support |

## Notes

- The CachyOS live ISO can hang on a black screen on this laptop. Boot the ISO with the nomodeset option, install, then boot the installed system normally without it.
- Panel Self Refresh causes flicker on the OLED panels, so `i915.enable_psr=0` is required there (harmless on the IPS model). The installer adds it via sdboot-manage or GRUB; with another bootloader, add it to the kernel command line yourself.
- The webcam is an Intel IPU6 MIPI device, not UVC. It needs `libcamera` and the PipeWire camera plugin, and only works in apps that use PipeWire cameras (Firefox, recent Chromium).
- The bottom panel occasionally comes back in the wrong state after suspend. The watch-displays service corrects it on the next USB event, or run `duo set-displays`. `duo-resume.service` re-applies the charge limit, which can reset across suspend.
- On the OLED model, to run both panels at 60 Hz on battery: `DUO_MODE=2880x1800@60 DUO_SCALE=1.75 duo both`.
- ICC profiles from the upstream repo are installed to `~/.local/share/icc`; apply them per panel in System Settings under Display & Monitor.

## Files

Everything lives in `duo-cachyos-kde/`:

```
duo                                  main script
bk.py                                keyboard backlight (from upstream)
install.sh                           installer
systemd/duo-brightness-sync.service  bottom panel follows top brightness
systemd/duo-bat-limit.service        charge limit at boot
systemd/duo-resume.service           re-apply limit after resume
systemd/duo-watch-displays.service   keyboard attach/detach handling
systemd/duo-watch-rotation.service   accelerometer handling
udev/99-zenbook-duo.rules            kb-backlight USB access, backlight perms
libinput/local-overrides.quirks      keyboard touchpad palm rejection (from upstream)
icc_color_profiles/                  from upstream repo
```

## Testing

`duo-cachyos-kde/test/run-tests.sh` runs everything against a mocked KDE/sysfs environment. On real hardware, sanity-check with `duo status`, `duo both`, and `duo set-tablet-mapping`.

License: BSD-2-Clause, same as upstream. Thanks to alesya-h for the original scripts.
