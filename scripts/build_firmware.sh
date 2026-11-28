#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKETCH_DIR="$ROOT_DIR/Firmware/Esp32Kvm"
BUILD_DIR="$ROOT_DIR/build/firmware"
FQBN="${ESP32_FQBN:-esp32:esp32:esp32:PartitionScheme=min_spiffs,UploadSpeed=115200}"

if command -v arduino-cli >/dev/null 2>&1; then
  ARDUINO_CLI="$(command -v arduino-cli)"
elif [[ -x "/Applications/Arduino IDE.app/Contents/Resources/app/lib/backend/resources/arduino-cli" ]]; then
  ARDUINO_CLI="/Applications/Arduino IDE.app/Contents/Resources/app/lib/backend/resources/arduino-cli"
else
  echo "Error: arduino-cli not found. Install Arduino IDE 2.x or arduino-cli." >&2
  exit 1
fi

echo "==> Compiling ESP32 firmware ($FQBN)..."
mkdir -p "$BUILD_DIR" "$BUILD_DIR/cache"
"$ARDUINO_CLI" compile --fqbn "$FQBN" --build-path "$BUILD_DIR/cache" --output-dir "$BUILD_DIR" "$SKETCH_DIR"

if [[ -n "${ESP32_PORT:-}" ]]; then
  echo "==> Uploading to $ESP32_PORT..."
  "$ARDUINO_CLI" upload -p "$ESP32_PORT" --fqbn "$FQBN" --input-dir "$BUILD_DIR" "$SKETCH_DIR"
fi

echo "==> Firmware build complete: $BUILD_DIR"
