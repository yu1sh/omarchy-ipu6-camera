#!/bin/bash
# Undoes install.sh. Keeps your omarchy-broadcast config.toml.
set -euo pipefail
conf=${XDG_CONFIG_HOME:-$HOME/.config}
installed=$(pacman -Qq)

maxine=$(grep -E '^omarchy-broadcast-maxine-[a-z]+-git$' <<<"$installed" || true)
if [ -n "$maxine" ]; then
  echo "These packages need omarchy-broadcast-git, and install.sh did not install them:
$maxine
Nothing was changed. If you no longer want them, remove them with \"sudo pacman -R\", then run this again." >&2
  exit 1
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
rm -f "$conf/systemd/user/wireplumber.service.d/30-omarchy-broadcast.conf" \
      "$conf/wireplumber/wireplumber.conf.d/50-ipu6-camera.conf"
systemctl --user daemon-reload
systemctl --user restart wireplumber.service
echo "dkms, onnxruntime-cpu and the v4l2loopback module are kept. Restart the computer to finish."
