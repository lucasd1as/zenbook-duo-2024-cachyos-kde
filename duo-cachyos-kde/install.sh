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
  libwacom sof-firmware power-profiles-daemon \
  libcamera pipewire-libcamera

echo "==> Installing duo to /opt/duo"
sudo mkdir -p /opt/duo
sudo install -m 755 duo /opt/duo/duo
sudo install -m 644 bk.py /opt/duo/bk.py
sudo ln -sf /opt/duo/duo /usr/local/bin/duo

echo "==> Installing udev rules"
sudo install -m 644 udev/99-zenbook-duo.rules /etc/udev/rules.d/
sudo udevadm control --reload && sudo udevadm trigger

echo "==> Installing libinput quirks (keyboard touchpad palm rejection)"
QUIRKS_DST=/etc/libinput/local-overrides.quirks
if [ ! -e "$QUIRKS_DST" ]; then
  sudo mkdir -p /etc/libinput
  sudo install -m 644 libinput/local-overrides.quirks "$QUIRKS_DST"
elif cmp -s libinput/local-overrides.quirks "$QUIRKS_DST"; then
  echo "    already installed"
else
  echo "    $QUIRKS_DST already exists and differs; merge libinput/local-overrides.quirks into it manually"
fi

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

echo "==> Kernel parameter i915.enable_psr=0 (OLED flicker fix)"
PSR_PARAM="i915.enable_psr=0"
SDBOOT_CONF="${SDBOOT_CONF:-/etc/sdboot-manage.conf}"
GRUB_CONF="${GRUB_CONF:-/etc/default/grub}"
add_param() { # $1 = config file, $2 = variable name
  if grep -qF "$PSR_PARAM" "$1"; then
    echo "    already set in $1"
    return 1
  fi
  sudo cp "$1" "$1.bak"
  if grep -q "^$2=\"" "$1"; then
    sudo sed -i "s/^\($2=\"[^\"]*\)\"/\1 $PSR_PARAM\"/" "$1"
  else
    echo "$2=\"$PSR_PARAM\"" | sudo tee -a "$1" > /dev/null
  fi
  echo "    added to $1 (backup: $1.bak)"
}
if grep -qwF "$PSR_PARAM" /proc/cmdline 2>/dev/null; then
  echo "    already active on the running kernel"
elif [ -f "$SDBOOT_CONF" ]; then
  if add_param "$SDBOOT_CONF" LINUX_OPTIONS; then sudo sdboot-manage gen; fi
elif [ -f "$GRUB_CONF" ]; then
  if add_param "$GRUB_CONF" GRUB_CMDLINE_LINUX_DEFAULT; then sudo grub-mkconfig -o /boot/grub/grub.cfg; fi
else
  echo "    couldn't detect the bootloader config; add $PSR_PARAM to your kernel command line manually"
fi

cat << 'EOM'

Done. Reboot to pick up the kernel parameter, then detach/attach the
keyboard: the bottom panel should follow automatically.
EOM
