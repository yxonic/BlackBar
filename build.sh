#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="BlackBar"
BUILD_DIR="$ROOT/build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"
INSTALL_DIR="${INSTALL_DIR:-$HOME/Applications}"

mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

swiftc -O \
  -framework Cocoa \
  -framework CoreAudio \
  -framework AudioToolbox \
  "$ROOT/Sources/main.swift" \
  -o "$APP_DIR/Contents/MacOS/$APP_NAME"

cp "$ROOT/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
codesign --force --deep --sign - "$APP_DIR" >/dev/null

echo "Built: $APP_DIR"

if [[ "${1:-}" == "install" ]]; then
  mkdir -p "$INSTALL_DIR"
  rm -rf "$INSTALL_DIR/$APP_NAME.app"
  cp -R "$APP_DIR" "$INSTALL_DIR/$APP_NAME.app"
  echo "Installed: $INSTALL_DIR/$APP_NAME.app"
fi
