#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "==> Generating TransLens.xcodeproj via XcodeGen..."
xcodegen generate

echo "==> Building TransLens (Release)..."
xcodebuild -project TransLens.xcodeproj -scheme TransLens -configuration Release build

BUILT_PRODUCTS_DIR="$(
  xcodebuild -project TransLens.xcodeproj -scheme TransLens -configuration Release -showBuildSettings \
    | awk -F ' = ' '/^[[:space:]]*BUILT_PRODUCTS_DIR = / { print $2; exit }'
)"

if [[ -z "${BUILT_PRODUCTS_DIR}" || ! -d "${BUILT_PRODUCTS_DIR}/TransLens.app" ]]; then
  echo "Error: Could not locate built TransLens.app in BUILT_PRODUCTS_DIR (${BUILT_PRODUCTS_DIR})." >&2
  exit 1
fi

OUT_DIR="${ROOT_DIR}/dist"
OUT_APP="${OUT_DIR}/TransLens.app"

rm -rf "${OUT_APP}"
mkdir -p "${OUT_DIR}"
ditto --norsrc --noextattr "${BUILT_PRODUCTS_DIR}/TransLens.app" "${OUT_APP}"
xattr -cr "${OUT_APP}" 2>/dev/null || true

echo "==> Release app exported to: ${OUT_APP}"
