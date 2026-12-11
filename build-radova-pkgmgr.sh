#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
# RADOVA_UPSTREAM_URL/BRANCH can point to a mirror; RADOVA_KEEP_BUILD=1 retains artifacts.
UPSTREAM_URL="${RADOVA_UPSTREAM_URL:-https://github.com/Seafoam-Labs/Shelly-ALPM.git}"
UPSTREAM_BRANCH="${RADOVA_UPSTREAM_BRANCH:-development}"
BRANDING_PATCH="$SCRIPT_DIR/radova-rebrand.patch"
ICONS_SRC_DIR="${RADOVA_ICONS_DIR:-$SCRIPT_DIR/radova-icons}"
REQUIRED_ICONS=(
  radova.png
  radova-tray.png
  radova-update.png
  radova-shell-symbolic.svg
  radova-updates-symbolic.svg
)

for command_name in git makepkg python3; do
  if ! command -v "$command_name" >/dev/null 2>&1; then
    printf 'ERROR: Required command not found: %s\n' "$command_name" >&2
    exit 1
  fi
done

if [[ ! -f "$BRANDING_PATCH" ]]; then
  printf 'ERROR: Branding patch not found: %s\n' "$BRANDING_PATCH" >&2
  exit 1
fi

for icon in "${REQUIRED_ICONS[@]}"; do
  if [[ ! -f "$ICONS_SRC_DIR/$icon" ]]; then
    printf 'ERROR: Required Radova icon not found: %s\n' "$ICONS_SRC_DIR/$icon" >&2
    exit 1
  fi
done

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/radova-pkgmgr-build.XXXXXX")"
SOURCE_DIR="$WORK_DIR/Shelly-ALPM"
PACKAGE_DIR="$WORK_DIR/package"

cleanup() {
  if [[ "${RADOVA_KEEP_BUILD:-0}" == 1 ]]; then
    printf 'Build files kept at: %s\n' "$WORK_DIR"
  else
    rm -rf -- "$WORK_DIR"
  fi
}
trap cleanup EXIT

printf '==> Cloning Shelly %s from %s...\n' "$UPSTREAM_BRANCH" "$UPSTREAM_URL"
git clone --branch "$UPSTREAM_BRANCH" "$UPSTREAM_URL" "$SOURCE_DIR"

printf '==> Applying Radova branding overlay...\n'
if ! git -C "$SOURCE_DIR" apply --3way --index --quiet --whitespace=nowarn "$BRANDING_PATCH"; then
  printf 'ERROR: Branding changes conflict with the upstream update.\n' >&2
  printf 'Review %s against the new upstream version before rebuilding.\n' "$BRANDING_PATCH" >&2
  exit 1
fi

printf '==> Installing Radova icons from %s...\n' "$ICONS_SRC_DIR"
mkdir -p "$SOURCE_DIR/assets"
for icon in "${REQUIRED_ICONS[@]}"; do
  install -m 644 -- "$ICONS_SRC_DIR/$icon" "$SOURCE_DIR/assets/$icon"
done

# makepkg clones the VCS source, so the branding overlay must be committed in this temporary clone.
git -C "$SOURCE_DIR" add --all
git -C "$SOURCE_DIR" \
  -c user.name='Radova Package Builder' \
  -c user.email='radova-build@localhost' \
  commit -m 'Apply Radova branding for package build'

mkdir -p "$PACKAGE_DIR"
cp -- "$SOURCE_DIR/PKGBUILD-git" "$PACKAGE_DIR/PKGBUILD"
cp -- \
  "$SOURCE_DIR/shellybuild.conf" \
  "$SOURCE_DIR/com.shellyorg.shelly.desktop" \
  "$SOURCE_DIR/com.shellyorg.shelly-notifications.desktop" \
  "$SOURCE_DIR/shelly-flatpak-integrate" \
  "$SOURCE_DIR/com.shellyorg.shelly.policy" \
  "$PACKAGE_DIR/"

python3 - "$PACKAGE_DIR/PKGBUILD" "$SOURCE_DIR" "$UPSTREAM_BRANCH" <<'PY'
from hashlib import sha256
from pathlib import Path
import re
import sys

pkgbuild_path = Path(sys.argv[1])
source_dir = Path(sys.argv[2]).resolve()
branch = sys.argv[3]
text = pkgbuild_path.read_text()

source_pattern = re.compile(r'(?m)^source=\("\$\{pkgname\}::git\+[^"\n]+"')
source_entry = f'source=("${{pkgname}}::git+{source_dir.as_uri()}#branch={branch}"'
text, count = source_pattern.subn(lambda _: source_entry, text, count=1)
if count != 1:
    raise SystemExit("ERROR: Could not locate the Git source entry in PKGBUILD-git.")

text, count = re.subn(
    r'(?m)^  pkgdesc="Shelly: A Modern Arch Package Manager \(git version\)"$',
    '  pkgdesc="Radova Package Manager: A Modern Package Manager for Radova"',
    text,
    count=1,
)
if count != 1:
    raise SystemExit("ERROR: Could not locate the Shelly package description in PKGBUILD-git.")

icon_lines = {
    '  install -Dm644 assets/shellylogo.png "$pkgdir/usr/share/icons/hicolor/256x256/apps/shelly.png"':
    '  install -Dm644 assets/radova.png "$pkgdir/usr/share/icons/hicolor/256x256/apps/radova.png"',
    '  install -Dm644 assets/shelly-updates-symbolic.svg "$pkgdir/usr/share/icons/hicolor/symbolic/apps/shelly-updates-symbolic.svg"':
    '  install -Dm644 assets/radova-updates-symbolic.svg "$pkgdir/usr/share/icons/hicolor/symbolic/apps/radova-updates-symbolic.svg"',
    '  install -Dm644 assets/shelly-shell-symbolic.svg "$pkgdir/usr/share/icons/hicolor/symbolic/apps/shelly-shell-symbolic.svg"':
    '  install -Dm644 assets/radova-shell-symbolic.svg "$pkgdir/usr/share/icons/hicolor/symbolic/apps/radova-shell-symbolic.svg"',
    '  install -Dm644 assets/shellylogo-tray.png "$pkgdir/usr/share/icons/hicolor/256x256/apps/shelly-tray.png"':
    '  install -Dm644 assets/radova-tray.png "$pkgdir/usr/share/icons/hicolor/256x256/apps/radova-tray.png"',
    '  install -Dm644 assets/shellylogo-update.png "$pkgdir/usr/share/icons/hicolor/256x256/apps/shelly-update.png"':
    '  install -Dm644 assets/radova-update.png "$pkgdir/usr/share/icons/hicolor/256x256/apps/radova-update.png"',
}
for old, new in icon_lines.items():
    if text.count(old) != 1:
        raise SystemExit(f"ERROR: Expected exactly one PKGBUILD icon entry: {old}")
    text = text.replace(old, new, 1)

source_files = (
    "shellybuild.conf",
    "com.shellyorg.shelly.desktop",
    "com.shellyorg.shelly-notifications.desktop",
    "shelly-flatpak-integrate",
    "com.shellyorg.shelly.policy",
)
checksums = ["'SKIP'"]
for filename in source_files:
    path = pkgbuild_path.parent / filename
    if not path.is_file():
        raise SystemExit(f"ERROR: Required PKGBUILD source is missing: {path}")
    checksums.append(f"'{sha256(path.read_bytes()).hexdigest()}'")

checksum_block = "sha256sums=(\n" + "\n".join(
    f"            {checksum}" for checksum in checksums
) + "\n)"
text, count = re.subn(
    r"(?ms)^sha256sums=\(.*?\)",
    lambda _: checksum_block,
    text,
    count=1,
)
if count != 1:
    raise SystemExit("ERROR: Could not locate sha256sums in PKGBUILD-git.")

pkgbuild_path.write_text(text)
PY

if ! bash -n "$PACKAGE_DIR/PKGBUILD"; then
  printf 'ERROR: Generated PKGBUILD has invalid shell syntax.\n' >&2
  exit 1
fi

revision="$(git -C "$SOURCE_DIR" rev-parse --short=12 HEAD)"
printf '==> Building Radova packages from upstream commit %s...\n' "$revision"
cd -- "$PACKAGE_DIR"
makepkg -si --nocheck

main_packages=("$PACKAGE_DIR"/shelly-git-[0-9]*.pkg.tar.zst)
flatpak_packages=("$PACKAGE_DIR"/shelly-flatpak-backend-git-[0-9]*.pkg.tar.zst)
if ((${#main_packages[@]} != 1)) || [[ ! -f "${main_packages[0]}" ]]; then
  printf 'ERROR: Expected one shelly-git package from makepkg.\n' >&2
  exit 1
fi
if ((${#flatpak_packages[@]} != 1)) || [[ ! -f "${flatpak_packages[0]}" ]]; then
  printf 'ERROR: Expected one shelly-flatpak-backend-git package from makepkg.\n' >&2
  exit 1
fi

MAIN_PACKAGE="$SCRIPT_DIR/radova-pkgmgr.pkg.tar.zst"
FLATPAK_PACKAGE="$SCRIPT_DIR/radova-pkgmgr-flatpak.pkg.tar.zst"
cp -f -- "${main_packages[0]}" "$MAIN_PACKAGE"
cp -f -- "${flatpak_packages[0]}" "$FLATPAK_PACKAGE"
printf '==> Saved packages:\n  %s\n  %s\n' "$MAIN_PACKAGE" "$FLATPAK_PACKAGE"
