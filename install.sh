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
# The next start boots the installed kernel, which can be newer than the running one.
base=$(cat "/usr/lib/modules/$(uname -r)/pkgbase" 2>/dev/null) || base=${headers%-headers}
kernel=$(pacman -Qql "$base" 2>/dev/null | sed -n 's|^/usr/lib/modules/\([^/]*\)/vmlinuz$|\1|p') || true
kernel=${kernel:-$(uname -r)}

echo "== 2/5 Build"
./build.sh

echo "== 3/5 Stop the virtual camera"
restore() {
  echo "The installation did not finish. Starting the virtual camera again." >&2
  sudo modprobe v4l2loopback || echo "Could not load v4l2loopback. Restart the computer to get the camera back." >&2
  [ -z "$daemon" ] || systemctl --user restart omarchy-broadcastd.service || true
  systemctl --user restart wireplumber.service || true
}
if [ "$kernel" != "$(uname -r)" ]; then
  # The modules of the running kernel may be gone: once unloaded, v4l2loopback could not come back.
  echo "Skipped: kernel $kernel is installed, but $(uname -r) is running. The new version starts after a restart."
elif [ -d /sys/module/v4l2loopback ]; then
  daemon=
  ! systemctl --user is-active -q omarchy-broadcastd.service || daemon=1
  trap restore EXIT
  systemctl --user stop wireplumber.service
  systemctl --user stop omarchy-broadcastd.service 2>/dev/null || true
  sudo modprobe -r v4l2loopback ||
    die "The virtual camera is in use. Close browsers and other camera apps, then run this again."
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
systemctl --user daemon-reload
systemctl --user enable omarchy-broadcastd.service
if [ "$kernel" = "$(uname -r)" ]; then
  sudo modprobe v4l2loopback
  systemctl --user restart omarchy-broadcastd.service wireplumber.service
  trap - EXIT
fi

# Without the module, dkms still succeeds.
driver=$(dkms status intel-ipu6-psys -k "$kernel")
echo "$driver"
if ! grep -q ': installed' <<<"$driver"; then
  max=$(sed -n 's/^BUILD_EXCLUSIVE_KERNEL_MAX="\(.*\)"$/\1/p' packages/intel-ipu6-camera-ov02c10/dkms.conf)
  if [ "$(printf '%s\n' "$max" "$kernel" | sort -V | tail -n 1)" = "$kernel" ]; then
    why="The driver supports kernels up to ${max%.*} only. Start an older kernel, or wait for an update of this repository."
  elif [ ! -d "/usr/lib/modules/$kernel/build" ]; then
    why="The headers of this kernel are missing. Install them, then run: sudo dkms autoinstall -k $kernel"
  else
    why="The build failed. To see why, run: sudo dkms autoinstall -k $kernel"
  fi
  die "The packages are installed, but the camera will not work: there is no intel-ipu6-psys driver for kernel $kernel.
$why"
fi
if [ "$kernel" = "$(uname -r)" ]; then
  sleep 3
  omarchy-broadcast status
fi
echo
echo "Now restart the computer, then choose \"Omarchy Broadcast\" as the camera in your apps."
grep -qs WebRtcPipeWireCamera "$conf"/{chrome,chromium,brave}-flags.conf ||
  echo "Chrome and Chromium also need the WebRtcPipeWireCamera flag: see README.md."
