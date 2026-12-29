#!/bin/bash
# Builds every package into dist/. Installs missing build dependencies with sudo.
# Extra arguments go to makepkg, for example --nodeps with a Rust toolchain from rustup.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
[ "$(id -u)" != 0 ] || { echo "Run this as your normal user, without sudo." >&2; exit 1; }
rm -rf dist; mkdir dist
export PKGDEST=$PWD/dist PKGEXT=.pkg.tar.zst
for dir in packages/*/; do
  echo "== $dir"
  # -C: the patches cannot be applied twice to an extracted source tree.
  # --nocheck: the test suite of omarchy-broadcast takes several minutes.
  (cd "$dir" && makepkg -sfcC --noconfirm --nocheck "$@")
done
rm -f dist/*-debug-*.pkg.tar.zst
ls -1 dist
