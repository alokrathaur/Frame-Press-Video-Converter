#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="FramePress"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"

echo "1. Ensuring bundled FFmpeg & FFprobe are ready..."
if [[ ! -x "$ROOT_DIR/FramePress/Resources/FFmpeg/bin/ffmpeg" || ! -x "$ROOT_DIR/FramePress/Resources/FFmpeg/bin/ffprobe" ]]; then
  "$ROOT_DIR/Scripts/bundle_ffmpeg.sh"
fi

echo "2. Building $APP_NAME (Release, arm64)..."
cd "$ROOT_DIR"
SDK_ARGS=()
if [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" && "$(xcode-select -p)" == "/Library/Developer/CommandLineTools" ]]; then
  export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
  SDK_ARGS=(--sdk "$SDKROOT")
fi
swift build -c release --arch arm64 "${SDK_ARGS[@]}"

BIN_PATH="$(swift build -c release --arch arm64 "${SDK_ARGS[@]}" --show-bin-path)/$APP_NAME"
if [[ ! -x "$BIN_PATH" ]]; then
  echo "Error: Built executable not found at $BIN_PATH" >&2
  exit 1
fi

echo "3. Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

cp "$ROOT_DIR/FramePress/Resources/Info.plist" "$CONTENTS/Info.plist"
cp "$ROOT_DIR/FramePress/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
cp -R "$ROOT_DIR/FramePress/Resources/Brand" "$RESOURCES_DIR/Brand"
cp -R "$ROOT_DIR/FramePress/Resources/FFmpeg" "$RESOURCES_DIR/FFmpeg"
cp "$ROOT_DIR/LICENSES.md" "$RESOURCES_DIR/LICENSES.md"
cp "$ROOT_DIR/README.md" "$RESOURCES_DIR/README.md"

# Ensure user-writable permissions before stripping extended attributes and signing
chmod -R u+w "$APP_BUNDLE"
chmod +x "$MACOS_DIR/$APP_NAME" "$RESOURCES_DIR/FFmpeg/bin/ffmpeg" "$RESOURCES_DIR/FFmpeg/bin/ffprobe"
xattr -cr "$APP_BUNDLE" || true

echo "4. Code signing bundled libraries, FFmpeg, FFprobe, and $APP_NAME.app..."
for lib in "$RESOURCES_DIR/FFmpeg/lib"/*.dylib; do
  codesign --force --sign - "$lib"
done
codesign --force --sign - "$RESOURCES_DIR/FFmpeg/bin/ffmpeg"
codesign --force --sign - "$RESOURCES_DIR/FFmpeg/bin/ffprobe"
codesign --force --sign - --entitlements "$ROOT_DIR/FramePress/Resources/FramePress.entitlements" "$APP_BUNDLE"

echo "5. Verifying signature..."
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

echo "Done! Built release app at: $APP_BUNDLE"
du -sh "$APP_BUNDLE"
