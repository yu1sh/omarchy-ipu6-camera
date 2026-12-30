#!/bin/bash
# Builds every package into dist/. Installs missing build dependencies with sudo.
# Extra arguments go to makepkg, for example --nodeps with a Rust toolchain from rustup.
# An older dist/ is replaced only once every package is built.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
[ "$(id -u)" != 0 ] || { echo "Run this as your normal user, without sudo." >&2; exit 1; }
# Beside dist/, so that it can be renamed into place.
tmp_dist=$(mktemp -d "$PWD/.dist.tmp.XXXXXX")
trap 'rm -rf "$tmp_dist"' EXIT
chmod 755 "$tmp_dist"
export PKGDEST=$tmp_dist PKGEXT=.pkg.tar.zst
for dir in packages/*/; do
  echo "== $dir"
  # The test suite of omarchy-broadcast takes several minutes. The face effects are
  # written here and tested in seconds, unless you pass --nocheck.
  check=(--nocheck)
  [ "$dir" != packages/omarchy-broadcast-face-effects/ ] || check=()
  # -C: the patches cannot be applied twice to an extracted source tree.
  (cd "$dir" && makepkg -sfcC --noconfirm "${check[@]}" "$@")
done
rm -f "$tmp_dist"/*-debug-*.pkg.tar.zst
for name in intel-ipu6-camera-ov02c10 omarchy-broadcast-git omarchy-broadcast-onnx-git \
  omarchy-broadcast-face-effects omarchy-onnx-model-mediapipe-landscape; do
  matches=("$tmp_dist"/"$name"-[0-9]*.pkg.tar.zst)
  [ -f "${matches[0]}" ] ||
    { echo "The build did not make $name. dist/ is unchanged." >&2; exit 1; }
done

if [ ! -e dist ]; then
  mv -T "$tmp_dist" dist
elif ! mv -T --exchange --no-copy "$tmp_dist" dist 2>/dev/null; then
  # An older coreutils, or a file system that cannot exchange two directories.
  old_dist=$(mktemp -d "$PWD/.dist.tmp.XXXXXX")
  mv -T dist "$old_dist"
  mv -T "$tmp_dist" dist || { mv -T "$old_dist" dist; exit 1; }
  rm -rf "$old_dist"
fi
rm -rf "$tmp_dist"
ls -1 dist
