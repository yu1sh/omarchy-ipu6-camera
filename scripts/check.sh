#!/bin/bash
# Checks the scripts and recipes without building the camera or changing the system.
#   --require-shellcheck  fail when shellcheck is not installed, instead of skipping it
#   --rust                also build and test the face effects, in a temporary directory
#                         (needs network, git, Rust and onnxruntime; SRCDEST is reused if set)
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
require_shellcheck='' rust=''
for arg in "$@"; do
  case $arg in
    --require-shellcheck) require_shellcheck=1 ;;
    --rust) rust=1 ;;
    -h|--help) sed -n '2,/^set /{/^set /d;s/^# \{0,1\}//;p}' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done
failed=0
fail() { echo "FAIL $*" >&2; failed=1; }

scripts=(*.sh scripts/*.sh packages/intel-ipu6-camera-ov02c10/check-dkms)
recipes=(packages/*/PKGBUILD packages/*/*.install)

echo "== Syntax"
for file in "${scripts[@]}" "${recipes[@]}"; do bash -n "$file" || fail "$file"; done
for file in "${scripts[@]}"; do [ -x "$file" ] || fail "$file is not executable"; done

echo "== shellcheck"
if command -v shellcheck >/dev/null; then
  shellcheck "${scripts[@]}" || fail "shellcheck"
  # makepkg reads the variables of a recipe and sets others (pkgname is one name in package()),
  # and stops at a failed cd. sed and perl get their own $ in single quotes.
  shellcheck -s bash -e SC2016,SC2034,SC2128,SC2154,SC2164 "${recipes[@]}" || fail "shellcheck, recipes"
elif [ -n "$require_shellcheck" ]; then
  fail "shellcheck is not installed"
else
  echo "Skipped: shellcheck is not installed."
fi

echo "== Sources"
# Prints "sum source" for each source of a recipe.
sources() (
  # shellcheck disable=SC1090
  source "$1"
  # shellcheck disable=SC2154
  [ "${#source[@]}" = "${#sha256sums[@]}" ] || { echo "${#source[@]} sources, but ${#sha256sums[@]} sums" >&2; exit 1; }
  for i in "${!source[@]}"; do echo "${sha256sums[i]} ${source[i]}"; done
)
for recipe in packages/*/PKGBUILD; do
  list=$(sources "$recipe") || { fail "$recipe"; continue; }
  while read -r sum src; do
    case $src in
      *git+*)
        [[ $src =~ \#commit=[0-9a-f]{40}$ ]] || fail "$recipe: not pinned to a commit: $src" ;;
      *://*)
        [[ $sum =~ ^[0-9a-f]{64}$ ]] || fail "$recipe: no checksum: $src" ;;
      *)
        file=${recipe%/*}/$src
        if [ ! -f "$file" ]; then fail "$recipe: missing: $src"
        elif [ "$(sha256sum <"$file")" != "$sum  -" ]; then fail "$recipe: wrong checksum: $src"
        fi ;;
    esac
  done <<<"$list"
done

if [ -n "$rust" ]; then
  echo "== Face effects"
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  dir=packages/omarchy-broadcast-face-effects
  mkdir "$tmp/recipe" "$tmp/sources"
  # Files only: a build here leaves directories behind.
  find "$dir" -maxdepth 1 -type f -exec cp -t "$tmp/recipe" {} +
  # makepkg runs the tests in check().
  (cd "$tmp/recipe" && SRCDEST=${SRCDEST:-$tmp/sources} PKGDEST=$tmp BUILDDIR=$tmp/build \
    makepkg -f --check --noconfirm) || fail "$dir"
fi

echo "== Doctor masking"
# Exercise mask() from doctor.sh against paths with spaces, quotes, parens, extra extensions and compound names.
if mask_out=$(bash -euo pipefail -c '
  eval "$(grep -E "^quote\(\)" doctor.sh)"
  eval "$(sed -n "/^mask()/,/^}/p" doctor.sh)"
  home_re=$(quote "/home/alice")
  user_raw=alice host_raw=workbox
  user_re=$(quote "$user_raw") host_re=$(quote "$host_raw")
  printf "%s\n" \
    "\"/home/alice/Pictures/O'\''Brien birthday.png\"" \
    "/home/alice/secret/file.txt" \
    "\"/mnt/share/Staff (London)/demo.mp4\"" \
    "/media/project/raw.avi" \
    "alice_laptop on workbox_1" | mask
'); then
  [ -n "$mask_out" ] || fail "doctor.sh mask produced no output"
  for leak in alice workbox "O'Brien" "demo.mp4" "raw.avi" "secret/file.txt"; do
    if grep -Fq "$leak" <<<"$mask_out"; then
      fail "doctor.sh mask leaked: $leak"
    fi
  done
else
  fail "doctor.sh mask test errored"
fi

[ "$failed" = 0 ] || { echo "Some checks failed." >&2; exit 1; }
echo "All checks passed."
