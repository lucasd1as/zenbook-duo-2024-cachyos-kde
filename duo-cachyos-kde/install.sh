#!/usr/bin/env bash
# Installer: Zenbook Duo 2024 (UX8406MA) support on CachyOS + KDE Plasma 6 (Wayland)
set -euo pipefail
cd "$(dirname "$(realpath "$0")")"

if [ "$EUID" -eq 0 ]; then
  echo "Run as your normal user. It will sudo where needed."; exit 1
fi

echo "==> Installing dependencies (pacman)"
sudo pacman -S --needed --noconfirm \
  inotify-tools iio-sensor-proxy jq usbutils python-pyusb \
  libwacom sof-firmware power-profiles-daemon

echo "==> Installing duo to /opt/duo"
sudo mkdir -p /opt/duo
sudo install -m 755 duo /opt/duo/duo
sudo install -m 644 bk.py /opt/duo/bk.py

echo "==> Installing udev rules"
sudo install -m 644 udev/99-zenbook-duo.rules /etc/udev/rules.d/
sudo udevadm control --reload && sudo udevadm trigger

echo "==> Installing system services (brightness sync, battery limit, resume hook)"
sudo install -m 644 systemd/duo-brightness-sync.service /etc/systemd/system/
sudo install -m 644 systemd/duo-bat-limit.service       /etc/systemd/system/
sudo install -m 644 systemd/duo-resume.service          /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now duo-brightness-sync.service duo-bat-limit.service
sudo systemctl enable duo-resume.service

echo "==> Installing user services (display watcher, rotation)"
mkdir -p "$HOME/.config/systemd/user"
install -m 644 systemd/duo-watch-displays.service "$HOME/.config/systemd/user/"
install -m 644 systemd/duo-watch-rotation.service "$HOME/.config/systemd/user/"
systemctl --user daemon-reload
systemctl --user enable --now duo-watch-displays.service duo-watch-rotation.service

echo "==> Mapping touch/pen to the correct panels (kwinrc)"
/opt/duo/duo set-tablet-mapping || echo "(run 'duo set-tablet-mapping' inside your Plasma session)"

echo "==> Installing ICC color profiles to ~/.local/share/icc (apply per-display in System Settings > Display > Color Profile)"
mkdir -p "$HOME/.local/share/icc"
cp -n icc_color_profiles/* "$HOME/.local/share/icc/" 2>/dev/null || true

cat << 'EOM'

Done. Remaining manual steps (see README-CACHYOS-KDE.md):
  1. Add kernel parameter i915.enable_psr=0 (OLED flicker fix)
     CachyOS/systemd-boot: append to LINUX_OPTIONS in /etc/sdboot-manage.conf
     then: sudo sdboot-manage gen
  2. Reboot.
  3. Detach/attach the keyboard: bottom panel should follow automatically.
EOM
