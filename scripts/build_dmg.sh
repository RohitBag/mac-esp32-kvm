#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/build/MacKVM.app"
DMG_STAGING="$ROOT_DIR/build/dmg_staging"
DMG_OUT="$ROOT_DIR/build/MacKVM-macOS-Universal.dmg"

if [[ ! -d "$APP_BUNDLE" ]]; then
  echo "Error: $APP_BUNDLE not found. Run scripts/build_app.sh first." >&2
  exit 1
fi

echo "==> Creating DMG installer at $DMG_OUT..."
rm -rf "$DMG_STAGING" "$DMG_OUT"
mkdir -p "$DMG_STAGING"
cp -R "$APP_BUNDLE" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"

hdiutil create \
  -volname "MacKVM" \
  -srcfolder "$DMG_STAGING" \
  -ov \
  -format UDZO \
  "$DMG_OUT"

rm -rf "$DMG_STAGING"
echo "==> Done: $DMG_OUT"
