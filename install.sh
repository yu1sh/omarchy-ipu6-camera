#!/bin/bash
# Builds and installs the camera, or updates it. Run as your normal user; it asks for sudo.
#   --force  skip the hardware check
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
die() { echo "$*" >&2; exit 1; }
[ "$(id -u)" != 0 ] || die "Run this as your normal user, without sudo."

product=$(cat /sys/class/dmi/id/product_name)
if [ "${1:-}" != --force ]; then
  grep -qsx 0x7d19 /sys/bus/pci/devices/*/device || die "No Meteor Lake IPU6 (8086:7d19) found. This camera stack does not support this computer."
  compgen -G '/sys/bus/i2c/devices/i2c-OVTI02C1:*' >/dev/null || die "No OV02C10 sensor (OVTI02C1) found. This camera stack does not support this computer."
  [ "$product" = "XPS 14 9440" ] || die "This is a $product. Only the XPS 14 9440 is tested: colours or orientation may be wrong elsewhere. Use --force to continue."
fi
other=$(grep -lsE '^[[:space:]]*options[[:space:]]+v4l2loopback' /etc/modprobe.d/*.conf || true)
[ -z "$other" ] || die "These files already set v4l2loopback options, which would conflict. Merge or remove them first:
$other"

echo "== 1/5 Packages from the repositories"
v4l2=v4l2loopback-dkms headers=linux-headers
case $(uname -r) in *-omarchy) v4l2=linux-omarchy-v4l2loopback headers=linux-omarchy-headers;; esac
sudo pacman -S --needed base-devel dkms "$headers" "$v4l2" onnxruntime-cpu

echo "== 2/5 Build"
./build.sh

echo "== 3/5 Stop the virtual camera"
if [ -d /sys/module/v4l2loopback ]; then
  systemctl --user stop wireplumber.service
  systemctl --user stop omarchy-broadcastd.service 2>/dev/null || true
  sudo modprobe -r v4l2loopback || {
    systemctl --user start wireplumber.service
    die "The virtual camera is in use. Close browsers and other camera apps, then run this again."; }
  systemctl --user start wireplumber.service
fi

echo "== 4/5 Install"
sudo pacman -U --needed dist/intel-ipu6-camera-ov02c10-*.pkg.tar.zst \
  dist/omarchy-broadcast-git-*.pkg.tar.zst dist/omarchy-broadcast-onnx-git-*.pkg.tar.zst \
  dist/omarchy-onnx-model-mediapipe-landscape-*.pkg.tar.zst \
  dist/omarchy-broadcast-face-effects-*.pkg.tar.zst
conf=${XDG_CONFIG_HOME:-$HOME/.config}
if [ -e "$conf/omarchy-broadcast/config.toml" ]; then
  cmp -s config/config.toml "$conf/omarchy-broadcast/config.toml" ||
    echo "Kept your $conf/omarchy-broadcast/config.toml. Compare it with config/config.toml."
else
  install -Dm644 config/config.toml "$conf/omarchy-broadcast/config.toml"
fi
install -Dm644 config/wireplumber-order.conf "$conf/systemd/user/wireplumber.service.d/30-omarchy-broadcast.conf"
install -Dm644 config/50-ipu6-camera.conf "$conf/wireplumber/wireplumber.conf.d/50-ipu6-camera.conf"

echo "== 5/5 Start"
sudo udevadm control --reload
sudo udevadm trigger --subsystem-match=intel-ipu6-psys
sudo modprobe v4l2loopback
systemctl --user daemon-reload
systemctl --user enable omarchy-broadcastd.service
systemctl --user restart omarchy-broadcastd.service wireplumber.service
sleep 3
dkms status intel-ipu6-psys
omarchy-broadcast status
echo
echo "Now restart the computer, then choose \"Omarchy Broadcast\" as the camera in your apps."
grep -qs WebRtcPipeWireCamera "$conf"/{chrome,chromium,brave}-flags.conf ||
  echo "Chrome and Chromium also need the WebRtcPipeWireCamera flag: see README.md."
