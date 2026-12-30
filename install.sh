#!/bin/bash
# Builds and installs the camera, or updates it. Run as your normal user; it asks for sudo.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
die() { echo "$*" >&2; exit 1; }
usage() {
  cat <<'EOF'
Usage: ./install.sh [--force] [--reinstall] [-- MAKEPKG-OPTIONS]

Builds and installs the camera, or updates it. Run it as your normal user.

  --force      continue on a computer other than the XPS 14 9440. The IPU6
               (8086:7d19) and the sensor (OVTI02C1) are still required.
  --reinstall  install the packages again even if their versions are unchanged
  -h, --help   show this help
  --           pass the options after it to makepkg, for example: -- --nodeps
               (--nodeps skips all makepkg dependency checks, so install other
               build dependencies first)
EOF
}

force='' reinstall='' build_args=()
while [ $# != 0 ]; do
  case $1 in
    -h|--help) usage; exit 0 ;;
    --force) force=1 ;;
    --reinstall) reinstall=1 ;;
    --) shift; build_args=("$@"); break ;;
    *) usage >&2; die "Unknown option: $1" ;;
  esac
  shift
done
# Only options that change neither what is built nor where it goes. --install, --rmdeps,
# --config, --dir and the like would install or remove packages early, or lose the result.
for arg in "${build_args[@]}"; do
  case $arg in
    -d|--nodeps|-A|--ignorearch|-L|--log|-m|--nocolor|--check|--nocheck|--holdver|--noprogressbar) ;;
    --skipchecksums|--skipinteg|--skippgpcheck) ;;
    *) die "install.sh does not pass $arg to makepkg: it could install packages early or change what is built.
Accepted: --nodeps --ignorearch --log --nocolor --check --nocheck --holdver --noprogressbar
          --skipchecksums --skipinteg --skippgpcheck (one by one, not combined like -dL)" ;;
  esac
done
[ "$(id -u)" != 0 ] || die "Run this as your normal user, without sudo."

has_ipu6() {
  local dev
  for dev in /sys/bus/pci/devices/*; do
    if grep -qsx 0x8086 "$dev/vendor" && grep -qsx 0x7d19 "$dev/device"; then return 0; fi
  done
  return 1
}
has_ipu6 || die "No Meteor Lake IPU6 (8086:7d19) found. This camera stack does not support this computer."
compgen -G '/sys/bus/i2c/devices/i2c-OVTI02C1:*' >/dev/null || die "No OV02C10 sensor (OVTI02C1) found. This camera stack does not support this computer."
product=$(cat /sys/class/dmi/id/product_name 2>/dev/null) || product="unknown computer"
if [ "$product" != "XPS 14 9440" ]; then
  [ -n "$force" ] || die "This is a $product. Only the XPS 14 9440 is tested: the camera may not work, or its colours or orientation may be wrong. Run ./doctor.sh, read \"Supported hardware\" in README.md, then use --force to continue."
  echo "This is a $product, which is untested. Continuing because of --force."
fi

secure_boot_on() {
  local var state
  for var in /sys/firmware/efi/efivars/SecureBoot-*; do
    [ -r "$var" ] || continue
    # Four bytes of attributes, then the value.
    [ "$(tail -c 1 "$var" | od -An -tu1 | tr -d ' ')" = 1 ]
    return
  done
  state=$(mokutil --sb-state 2>/dev/null) || return 1
  [[ $state == *"SecureBoot enabled"* ]]
}
if secure_boot_on; then
  echo "WARNING: Secure Boot is on. The camera needs a driver that DKMS builds on this computer, which is
not signed with a key your firmware trusts. The kernel may refuse to load it, and then the camera
does not work. Turn Secure Boot off, or sign the DKMS modules with a key you enrolled." >&2
fi

valid_combined_loopback() {
  local file=$1
  local -a lines=()
  mapfile -t lines < <(grep -E '^[[:space:]]*options[[:space:]]+v4l2loopback([[:space:]]|$)' "$file" || true)
  [ "${#lines[@]}" = 1 ] || return 1
  local line=${lines[0]}
  [[ $line =~ (^|[[:space:]])video_nr=([0-9]+,)*60(,|[[:space:]]|$) ]] &&
    [[ $line =~ (^|[[:space:]])card_label=\"[^\"]*Omarchy\ Broadcast[^\"]*\" ]] &&
    [[ $line =~ (^|[[:space:]])exclusive_caps=([01]+,)*1(,|[[:space:]]|$) ]]
}

# The files whose v4l2loopback options are in effect. A file hides those of the same name
# in the directories after it.
loopback_files() {
  local dir file
  local -A seen=()
  for dir in /etc/modprobe.d /run/modprobe.d /usr/local/lib/modprobe.d /usr/lib/modprobe.d; do
    for file in "$dir"/*.conf; do
      [ -e "$file" ] && [ -z "${seen[${file##*/}]:-}" ] || continue
      seen[${file##*/}]=1
      [ "$file" != /usr/lib/modprobe.d/intel-ipu6-camera.conf ] || continue
      if grep -qsE '^[[:space:]]*options[[:space:]]+v4l2loopback([[:space:]]|$)' "$file"; then echo "$file"; fi
    done
  done
}
merged=/etc/modprobe.d/intel-ipu6-camera.conf
conflicts=()
while read -r file; do
  if [ "$file" = "$merged" ] && valid_combined_loopback "$file"; then
    echo "Keeping your combined v4l2loopback settings in $file."
  else
    conflicts+=("$file")
  fi
done < <(loopback_files)
[ "${#conflicts[@]}" = 0 ] || die "These files already set v4l2loopback options, for example for the virtual camera of OBS:
$(printf '  %s\n' "${conflicts[@]}")
Only one set of options takes effect. Combine them in $merged
(with video_nr including 60, card_label including \"Omarchy Broadcast\" and exclusive_caps including 1),
as described under \"OBS and other virtual cameras\" in README.md, then run this again."

for file in {/etc,/run,/usr/local/lib}/modprobe.d/intel-ipu6-camera.conf; do
  [ -e "$file" ] || continue
  valid_combined_loopback "$file" || die "$file hides the settings of the virtual camera that the package installs,
and does not define a valid combined options v4l2loopback line (video_nr=60, card_label=\"...Omarchy Broadcast...\", exclusive_caps=1).
Remove it, or fix it as described under \"OBS and other virtual cameras\" in README.md."
done

echo "== 1/5 Packages from the repositories"
release=$(uname -r)
if ! base=$(cat "/usr/lib/modules/$release/pkgbase" 2>/dev/null); then
  # A kernel update removes the directory of the running kernel.
  case $release in
    *-omarchy) base=linux-omarchy ;;
    *-lts) base=linux-lts ;;
    *-zen*) base=linux-zen ;;
    *-hardened*) base=linux-hardened ;;
    *-arch*) base=linux ;;
    *) die "Could not tell which package the running kernel $release comes from. Installed kernels:
$(cat /usr/lib/modules/*/pkgbase 2>/dev/null || echo "none found")
Restart the computer into one of them, then run this again." ;;
  esac
fi
packages=(base-devel dkms)
if pacman -Si "$base-headers" >/dev/null 2>&1; then
  packages+=("$base-headers")
elif ! pacman -Qq "$base-headers" >/dev/null 2>&1; then
  die "There is no $base-headers package in your repositories, and it is not installed. The driver needs
the headers of the kernel $base. Refresh the repositories with \"omarchy update\" (or \"sudo pacman -Syu\"),
install the headers from where the kernel came from, or start a kernel such as linux-omarchy or linux."
fi
case $base in
  linux-omarchy) packages+=(linux-omarchy-v4l2loopback) ;;
  *) packages+=(v4l2loopback-dkms) ;;
esac
# Any ONNX Runtime will do; they conflict with one another. pacman -T exits with 127 for a missing package.
missing=$(pacman -T 'onnxruntime>=1.29') && status=0 || status=$?
case $status in
  0) ;;
  127) packages+=(onnxruntime-cpu) ;;
  *) die "pacman could not check for ONNX Runtime (exit code $status). $missing" ;;
esac
sudo pacman -S --needed "${packages[@]}"
# The next start boots the installed kernel, which can be newer than the running one.
kernel=$(pacman -Qql "$base" 2>/dev/null | sed -n 's|^/usr/lib/modules/\([^/]*\)/vmlinuz$|\1|p') || true
kernel=${kernel:-$release}

echo "== 2/5 Build"
./build.sh "${build_args[@]}"
built=()
for name in intel-ipu6-camera-ov02c10 omarchy-broadcast-git omarchy-broadcast-onnx-git \
  omarchy-onnx-model-mediapipe-landscape omarchy-broadcast-face-effects; do
  built+=(dist/"$name"-[0-9]*.pkg.tar.zst)
done
changed=$reinstall
for file in "${built[@]}"; do
  new=$(pacman -Qp "$file")
  [ "$(pacman -Q "${new% *}" 2>/dev/null)" = "$new" ] || changed=1
done
# Asked for now, so that sound and camera do not wait for the password while they are stopped.
sudo -v

echo "== 3/5 Stop the virtual camera"
restore() {
  echo "The installation did not finish. Starting the virtual camera again." >&2
  sudo modprobe v4l2loopback || echo "Could not load v4l2loopback. Restart the computer to get the camera back." >&2
  systemctl --user daemon-reload || true
  [ -z "$daemon" ] || systemctl --user restart omarchy-broadcastd.service || true
  [ -z "$wp" ] || systemctl --user restart wireplumber.service || true
}
if [ -z "$changed" ]; then
  echo "Skipped: these versions are already installed."
elif [ "$kernel" != "$release" ]; then
  # The modules of the running kernel may be gone: once unloaded, v4l2loopback could not come back.
  echo "Skipped: kernel $kernel is installed, but $release is running. The new version starts after a restart."
elif [ -d /sys/module/v4l2loopback ]; then
  echo "Sound may pause until the installation is done."
  daemon='' wp=''
  ! systemctl --user is-active -q omarchy-broadcastd.service || daemon=1
  ! systemctl --user is-active -q wireplumber.service || wp=1
  trap restore EXIT
  # WirePlumber stays stopped until the end: starting it would start the daemon too.
  systemctl --user stop wireplumber.service
  systemctl --user stop omarchy-broadcastd.service 2>/dev/null || true
  sudo modprobe -r v4l2loopback ||
    die "The virtual camera is in use. Close browsers and other camera apps, then run this again."
fi

echo "== 4/5 Install"
if [ -n "$changed" ]; then
  needed=(--needed)
  [ -z "$reinstall" ] || needed=()
  sudo pacman -U "${needed[@]}" "${built[@]}"
else
  echo "Skipped: these versions are already installed. Use --reinstall to install them again."
fi
conf=${XDG_CONFIG_HOME:-$HOME/.config}
if [ -e "$conf/omarchy-broadcast/config.toml" ] || [ -L "$conf/omarchy-broadcast/config.toml" ]; then
  cmp -s config/config.toml "$conf/omarchy-broadcast/config.toml" ||
    echo "Kept your $conf/omarchy-broadcast/config.toml. Compare it with config/config.toml."
else
  install -Dm644 config/config.toml "$conf/omarchy-broadcast/config.toml"
fi
# Older versions put these two files in your home directory. The package has them now.
migrate() {
  [ -e "$1" ] || [ -L "$1" ] || return 0
  if [ -L "$1" ]; then
    echo "WARNING: kept symlink $1. The package installs $2 now; remove the symlink unless you manage it on purpose." >&2
  elif [ -f "$1" ] && cmp -s "$1" "$2"; then
    rm -f "$1"
    echo "Removed $1: the package installs the same file."
  else
    echo "WARNING: kept $1, which differs from $2 and is used instead of it.
Remove it unless you changed it on purpose." >&2
  fi
}
migrate "$conf/systemd/user/wireplumber.service.d/30-omarchy-broadcast.conf" \
  /usr/lib/systemd/user/wireplumber.service.d/30-omarchy-broadcast.conf
migrate "$conf/wireplumber/wireplumber.conf.d/50-ipu6-camera.conf" \
  /usr/share/wireplumber/wireplumber.conf.d/50-ipu6-camera.conf

echo "== 5/5 Start"
sudo udevadm control --reload
sudo udevadm trigger --subsystem-match=intel-ipu6-psys
systemctl --user daemon-reload
systemctl --user enable omarchy-broadcastd.service
if [ "$kernel" = "$release" ]; then
  sudo modprobe v4l2loopback
  if [ -n "$changed" ]; then
    systemctl --user restart omarchy-broadcastd.service wireplumber.service
  else
    systemctl --user start omarchy-broadcastd.service wireplumber.service
  fi
  trap - EXIT
fi

# Without the module, dkms still succeeds.
driver=$(dkms status intel-ipu6-psys -k "$kernel") || die "The packages are installed, but dkms could not tell whether the camera driver is there."
echo "$driver"
if ! grep -q ': installed' <<<"$driver"; then
  # The check that also runs after kernel updates explains why.
  /usr/lib/omarchy-ipu6-camera/check-dkms <<<"usr/lib/modules/$kernel/modules.order"
  die "The packages are installed, but the camera will not work until the driver is built for kernel $kernel."
fi
if [ "$kernel" = "$release" ]; then
  [ -z "$changed" ] || sleep 3
  omarchy-broadcast status
fi
echo
[ -z "$changed" ] || echo "Now restart the computer, then choose \"Omarchy Broadcast\" as the camera in your apps."
has_browser_pipewire_flag() {
  local file active_flags
  for file in "$conf"/{chrome,chromium,brave}-flags.conf; do
    [ -r "$file" ] || continue
    active_flags=$(grep -v '^[[:space:]]*#' "$file" || true)
    grep -qE '(^|[[:space:]])--enable-features=([^[:space:]]*,)?WebRtcPipeWireCamera(,|[[:space:]]|$)' <<<"$active_flags" && return 0
  done
  return 1
}
has_browser_pipewire_flag ||
  echo "Chrome, Chromium and Brave also need the WebRtcPipeWireCamera flag: see README.md."
