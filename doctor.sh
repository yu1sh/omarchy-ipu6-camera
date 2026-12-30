#!/bin/bash
# Prints what a bug report about the camera needs. It does not change system or user
# settings (it uses temporary files for inspection and removes them on exit), needs no
# sudo and does not open the camera.
#   --logs   also print recent deduplicated warning lines (review carefully before posting)
set -uo pipefail
show_logs=''
for arg in "$@"; do
  case $arg in
    --logs) show_logs=1 ;;
    -h|--help) sed -n '2,/^set /{/^set /d;s/^# \{0,1\}//;p}' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done
[ "$(id -u)" != 0 ] || { echo "Run this as your normal user, without sudo." >&2; exit 1; }
conf=${XDG_CONFIG_HOME:-$HOME/.config}
# GStreamer would otherwise write its plugin cache to your home directory.
tmp=$(mktemp -d 2>/dev/null) || tmp=
trap '[ -z "$tmp" ] || rm -rf "$tmp"' EXIT

section() { printf '\n== %s\n' "$1"; }
row() { printf '%-38s %s\n' "$1" "$2"; }
have() { command -v "$1" >/dev/null; }
read_file() { cat "$1" 2>/dev/null || echo "${2:-unknown}"; }
# shellcheck disable=SC2001
quote() { sed 's/[][\.*^$|(){}+?&#\\]/\\&/g' <<<"$1"; }
home_re=$(quote "$HOME")
user_raw=$(id -un) host_raw=$(uname -n)
user_re=$(quote "$user_raw") host_re=$(quote "$host_raw")
# Best-effort masking for external text (paths, media files, user/host names).
# Users should still review output before posting publicly.
mask() {
  local ext='jpe?g|png|webp|gif|bmp|avif|tiff?|heic|webm|mp4|mkv|mov|avi|m4v|flv|wmv'
  local -a expr=(
    -e "s#\"${home_re}[^\"]*\"#\"[home]\"#g"
    -e "s#'${home_re}[^']*'#'[home]'#g"
    -e "s#${home_re}(/[^[:space:]\"'\`]+)*#[home]#g"
    -e "s#\"/[^\"]*\\.(${ext})\"#\"[media file]\"#Ig"
    -e "s#'/[^']*\\.(${ext})'#'[media file]'#Ig"
    -e "s#/[^[:space:]\"'\`]*\\.(${ext})#[media file]#Ig"
  )
  if [ "${#user_raw}" -ge 3 ]; then
    expr+=(-e "s#(^|[^[:alnum:]])${user_re}([^[:alnum:]]|$)#\\1[user]\\2#g")
  else
    expr+=(-e "s#\\b${user_re}\\b#[user]#g")
  fi
  if [ "${#host_raw}" -ge 3 ]; then
    expr+=(-e "s#(^|[^[:alnum:]])${host_re}([^[:alnum:]]|$)#\\1[host]\\2#g")
  else
    expr+=(-e "s#\\b${host_re}\\b#[host]#g")
  fi
  sed -E "${expr[@]}"
}

echo "omarchy-ipu6-camera doctor (no settings changed; temporary files only)"

section "1. Hardware"
row "Computer" "$(read_file /sys/class/dmi/id/sys_vendor) $(read_file /sys/class/dmi/id/product_name)"
ipu='' ipu_supported=''
for dev in /sys/bus/pci/devices/*; do
  [ "$(read_file "$dev/vendor")" = 0x8086 ] || continue
  id=$(read_file "$dev/device"); id=${id#0x}
  driver=$(readlink "$dev/driver") || driver=none
  case $id in
    7d19) ipu=1 ipu_supported=1; row "Image processor" "8086:$id, driver ${driver##*/} (Meteor Lake IPU6, supported)" ;;
    9a19|4e19|465d|462e|a75d) ipu=1; row "Image processor" "8086:$id, driver ${driver##*/} (another IPU6, not supported)" ;;
    645d|b05d) ipu=1; row "Image processor" "8086:$id, driver ${driver##*/} (IPU7, not supported)" ;;
  esac
done
[ -n "$ipu" ] || row "Image processor" "no Intel IPU6 or IPU7 found"
sensor='' sensor_i2c=''
for dev in /sys/bus/acpi/devices/{OVTI,HIMX,INT3537}*; do
  # The firmware lists every sensor of the series. 15 means that it is in this computer.
  [ "$(read_file "$dev/status" 0)" = 15 ] || continue
  name=${dev##*/}; name=${name%%:*}
  case $name in
    OVTI02C1)
      sensor=1
      if compgen -G '/sys/bus/i2c/devices/i2c-OVTI02C1:*' >/dev/null; then
        sensor_i2c=1
        note="OV02C10, connected over I2C (supported)"
      else
        note="OV02C10, present in ACPI only (kernel did not attach an I2C device; install.sh will stop)"
      fi ;;
    HIMX*) note="usually the infrared camera, not used here" ;;
    *) note="not supported" ;;
  esac
  row "Sensor" "$name ($note)"
  # The kernel names the node <sensor>-<port> when it connects the sensor.
  for node in /sys/kernel/software_nodes/"$name"-*; do
    [ -e "$node" ] || continue
    port=${node##*-}
    [ "$name" != OVTI02C1 ] || [ "$port" = 4 ] || port="$port (this repository expects 4, so the camera will not work as it is)"
    row "  CSI port" "$port"
  done
done
[ -n "$sensor" ] || row "Sensor" "no OVTI02C1 (OV02C10) found"
if [ -n "$ipu_supported" ] && [ -n "$sensor_i2c" ]; then
  row "install.sh hardware check" "passes (use --force if not XPS 14 9440)"
else
  row "install.sh hardware check" "fails (requires 8086:7d19 and I2C device i2c-OVTI02C1:*)"
fi
row "  Rotation" "cannot be read without opening the camera (this repository assumes 180 degrees)"

section "2. Kernel and Secure Boot"
running=$(uname -r)
row "Running" "$running"
for dir in /usr/lib/modules/*/; do
  [ -e "$dir/modules.order" ] || continue
  kernel=$(basename "$dir")
  headers="headers missing"; [ ! -d "$dir/build/include" ] || headers="headers installed"
  row "Installed" "$kernel ($(read_file "$dir/pkgbase" "unknown package"), $headers)"
done
[ -d "/usr/lib/modules/$running" ] || row "" "The running kernel is no longer installed. Restart the computer."
state=unknown
[ -d /sys/firmware/efi ] || state="off (no UEFI)"
for var in /sys/firmware/efi/efivars/SecureBoot-*; do
  [ -r "$var" ] || continue
  state=off
  [ "$(tail -c 1 "$var" | od -An -tu1 | tr -d ' ')" != 1 ] || state="on (it can block the camera driver)"
done
row "Secure Boot" "$state"

section "3. Driver and DKMS"
for module in intel_ipu6 intel_ipu6_isys intel_ipu6_psys ov02c10 ivsc_csi v4l2loopback; do
  state="not loaded"; [ ! -d "/sys/module/$module" ] || state=loaded
  row "$module" "$state"
done
if ! have dkms; then
  row "dkms intel-ipu6-psys" "dkms is not installed"
elif ! status=$(dkms status intel-ipu6-psys 2>&1); then
  row "dkms intel-ipu6-psys" "could not be read: $(mask <<<"$status" | head -n 2 | tr '\n' ' ')"
elif [ -z "$status" ]; then
  row "dkms intel-ipu6-psys" "not installed"
else
  while read -r line; do row "dkms" "$(mask <<<"$line")"; done <<<"$status"
fi

section "4. Packages"
for package in intel-ipu6-camera-ov02c10 omarchy-broadcast-git omarchy-broadcast-onnx-git \
  omarchy-broadcast-face-effects omarchy-onnx-model-mediapipe-landscape linux-firmware-intel; do
  version=$(pacman -Q "$package" 2>/dev/null) || version="$package not installed"
  row "$package" "${version#* }"
done
runtime=$(pacman -Qq 2>/dev/null | grep '^onnxruntime') || runtime=
[ -n "$runtime" ] || row "onnxruntime" "not installed"
for package in $runtime; do row "$package" "$(pacman -Q "$package" | cut -d' ' -f2)"; done

section "5. Devices and permissions"
for dev in /dev/ipu-psys0 /dev/video60; do
  if [ ! -e "$dev" ]; then row "$dev" "missing"; continue; fi
  access="no access"; if [ -r "$dev" ] && [ -w "$dev" ]; then access="you can read and write it"; fi
  name=
  if [ "$dev" = /dev/video60 ]; then
    raw_name=$(read_file /sys/class/video4linux/video60/name)
    if [ "$raw_name" != "Omarchy Broadcast" ]; then raw_name=$(mask <<<"$raw_name"); fi
    name="\"$raw_name\", "
  fi
  row "$dev" "$name$access"
done
member=no; ! grep -qw video <<<"$(id -nG)" || member=yes
row "In the video group" "$member (not needed while you are logged in at the computer)"

section "6. Services and status"
for unit in wireplumber.service omarchy-broadcastd.service; do
  active=$(systemctl --user is-active "$unit" 2>/dev/null)
  enabled=$(systemctl --user is-enabled "$unit" 2>/dev/null)
  row "$unit" "${active:-unknown}, ${enabled:-not installed}"
done
plugin=/usr/lib/gstreamer-1.0/libgsticamerasrc.so
if [ ! -e "$plugin" ]; then
  row "icamerasrc" "not installed"
elif [ -z "$tmp" ] || ! have gst-inspect-1.0; then
  row "icamerasrc" "not checked (needs gst-inspect-1.0 and a temporary directory)"
elif GST_REGISTRY=$tmp/registry GST_PLUGIN_SYSTEM_PATH_1_0=$tmp GST_PLUGIN_PATH_1_0='' \
  timeout 20 gst-inspect-1.0 "$plugin" >"$tmp/inspect" 2>&1 && grep -q icamerasrc "$tmp/inspect"; then
  row "icamerasrc" "loads"
else
  row "icamerasrc" "does not load"; tail -n 3 "$tmp/inspect" | mask
fi
# Asking a stopped daemon would start it.
if [ "$(systemctl --user is-active omarchy-broadcastd.service 2>/dev/null)" != active ]; then
  row "omarchy-broadcast status" "not asked, because the daemon is not running"
elif ! have jq; then
  row "omarchy-broadcast status" "not shown, because jq is not installed"
elif ! status=$(timeout 10 omarchy-broadcast status --json 2>/dev/null); then
  row "omarchy-broadcast status" "no answer"
else
  jq -r '{state, enabled, active_camera, active_camera_name, output_mode, effect,
      has_error: ((.error // "") != ""), has_warning: ((.warning // "") != ""),
      delivered_fps: .camera_health.delivered_fps} | to_entries[] | "\(.key)\t\(.value)"' <<<"$status" 2>/dev/null |
    mask | while IFS=$'\t' read -r key value; do row "  $key" "${value:--}"; done
  if [ -n "$show_logs" ]; then
    jq -r '{error, warning} | to_entries[] | select(.value != null and .value != "") | "\(.key)\t\(.value)"' <<<"$status" 2>/dev/null |
      mask | while IFS=$'\t' read -r key value; do row "  $key" "$value"; done
  fi
fi

section "7. Settings and conflicts"
options=$(modprobe --showconfig 2>/dev/null | grep -E '^options v4l2loopback ' | mask)
row "v4l2loopback options" "${options:-none}"
[ "$(grep -c . <<<"$options")" -lt 2 ] || row "" "Several files set options. Combine them: see README.md."
for file in {/etc,/run,/usr/local/lib}/modprobe.d/intel-ipu6-camera.conf; do
  [ ! -e "$file" ] || row "Own combined options" "$file"
done
compare() {
  local state
  if [ ! -e "$conf/$1" ] && [ ! -L "$conf/$1" ]; then state="not there (normal)"
  elif cmp -s "$conf/$1" "$2"; then state="same as the package (install.sh removes it)"
  elif [ ! -s "$conf/$1" ]; then state="empty: turns the package's file off"
  elif [ ! -e "$2" ]; then state="there, and the installed package has none (from an older version?)"
  else state="your own version, used instead of the package's"; fi
  row "In your home: ${1##*/}" "$state"
}
compare systemd/user/wireplumber.service.d/30-omarchy-broadcast.conf \
  /usr/lib/systemd/user/wireplumber.service.d/30-omarchy-broadcast.conf
compare wireplumber/wireplumber.conf.d/50-ipu6-camera.conf \
  /usr/share/wireplumber/wireplumber.conf.d/50-ipu6-camera.conf
others=0
for file in "$conf"/systemd/user/wireplumber.service.d/*.conf "$conf"/wireplumber/wireplumber.conf.d/*.conf; do
  case ${file##*/} in 30-omarchy-broadcast.conf|50-ipu6-camera.conf|'*.conf') ;; *) others=$((others + 1)) ;; esac
done
row "Other WirePlumber files" "$others in your home"
for browser in chrome chromium brave; do
  file=$conf/$browser-flags.conf
  if [ ! -e "$file" ]; then
    state="no flags file"
  else
    active_flags=$(grep -v '^[[:space:]]*#' "$file" 2>/dev/null || true)
    if grep -qE '(^|[[:space:]])--disable-features=([^[:space:]]*,)?WebRtcPipeWireCamera(,|[[:space:]]|$)' <<<"$active_flags"; then
      state="WebRtcPipeWireCamera disabled"
    elif grep -qE '(^|[[:space:]])--enable-features=([^[:space:]]*,)?WebRtcPipeWireCamera(,|[[:space:]]|$)' <<<"$active_flags"; then
      state="WebRtcPipeWireCamera set"
    else
      state="WebRtcPipeWireCamera missing"
    fi
  fi
  row "$browser" "$state"
done

section "8. Recent warnings"
log() {
  local title=$1 lines count; shift
  # -o cat leaves out the host name.
  if ! lines=$(journalctl -b -p warning..emerg -n 20 -o cat --no-pager "$@" 2>/dev/null); then
    row "$title" "not readable"
    return
  fi
  if [ -z "$lines" ]; then
    row "$title" "none"
    return
  fi
  count=$(grep -c . <<<"$lines")
  if [ -n "$show_logs" ]; then
    echo "$title ($count lines, review before posting):"
    mask <<<"$lines" | sort | uniq -c | sort -rn
  else
    row "$title" "$count warning/error line(s) in this boot (run ./doctor.sh --logs to inspect)"
  fi
}
log "omarchy-broadcastd" --user -u omarchy-broadcastd
log "Kernel, about the camera" -k -g 'ipu6|ov02c10|ivsc|vsc-tp|ljca|v4l2loopback'
exit 0
