#!/bin/bash
# Undoes install.sh. Keeps your omarchy-broadcast config.toml.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
die() { echo "$*" >&2; exit 1; }
[ "$(id -u)" != 0 ] || die "Run this as your normal user, without sudo."
conf=${XDG_CONFIG_HOME:-$HOME/.config}
installed=$(pacman -Qq)

maxine=$(grep -E '^omarchy-broadcast-maxine-[a-z]+-git$' <<<"$installed" || true)
if [ -n "$maxine" ]; then
  die "These packages need omarchy-broadcast-git, and install.sh did not install them:
$maxine
Nothing was changed. If you no longer want them, remove them with \"sudo pacman -R\", then run this again."
fi

mapfile -t packages < <(grep -xE 'omarchy-broadcast-(face-effects|onnx-git|git)|omarchy-onnx-model-mediapipe-landscape|intel-ipu6-camera-ov02c10' <<<"$installed")
if [ "${#packages[@]}" != 0 ]; then
  # Disabled first, because systemctl reports an error once the unit file is gone.
  # Stopped only afterwards, so the camera keeps running if the removal fails.
  if systemctl --user is-enabled -q omarchy-broadcastd.service; then
    trap 'echo "The packages were not removed. Your settings are unchanged." >&2
      systemctl --user enable omarchy-broadcastd.service' EXIT
    systemctl --user disable omarchy-broadcastd.service
  fi
  sudo pacman -R "${packages[@]}"
  trap - EXIT
fi
systemctl --user stop omarchy-broadcastd.service 2>/dev/null || true
# Older versions put copies of these two files in your home directory. Re-check right
# before deleting, and keep symlinks or files the user edited.
for file in systemd/user/wireplumber.service.d/30-omarchy-broadcast.conf \
  wireplumber/wireplumber.conf.d/50-ipu6-camera.conf; do
  target=$conf/$file
  [ -e "$target" ] || [ -L "$target" ] || continue
  if [ -L "$target" ]; then
    printf 'Kept symlink %s: remove it if you do not manage it on purpose.\n' "$target"
  elif [ -f "$target" ] && cmp -s "$target" "packages/intel-ipu6-camera-ov02c10/${file##*/}"; then
    rm -f "$target"
  else
    printf 'Kept %s: it is not the file that install.sh made. Remove it if you do not need it.\n' "$target"
  fi
done
systemctl --user daemon-reload
systemctl --user restart wireplumber.service
echo "Kept: $conf/omarchy-broadcast, and packages such as dkms, onnxruntime-cpu and v4l2loopback.
Restart the computer to finish."
