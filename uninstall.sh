#!/bin/bash
# Undoes install.sh. Keeps your omarchy-broadcast config.toml.
set -uo pipefail
conf=${XDG_CONFIG_HOME:-$HOME/.config}
systemctl --user disable --now omarchy-broadcastd.service
rm -f "$conf/systemd/user/wireplumber.service.d/30-omarchy-broadcast.conf" \
      "$conf/wireplumber/wireplumber.conf.d/50-ipu6-camera.conf"
mapfile -t modules < <(pacman -Qq | grep -E '^omarchy-broadcast-(face-effects|(onnx|maxine-[a-z]+)-git)$')
sudo pacman -R "${modules[@]}" omarchy-broadcast-git omarchy-onnx-model-mediapipe-landscape intel-ipu6-camera-ov02c10
systemctl --user daemon-reload
systemctl --user restart wireplumber.service
echo "dkms, onnxruntime-cpu and the v4l2loopback module are kept. Restart the computer to finish."
