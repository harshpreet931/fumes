#!/bin/zsh
# Builds Fumes.app (menu-bar only, no Dock icon) into ./dist
#
#   ./build.sh               universal (Apple silicon + Intel) release build
#   ./build.sh --native      faster, current architecture only
#   ./build.sh --zip         also produce dist/Fumes.zip for a release
#
# VERSION=1.2.0 ./build.sh   stamps the version into Info.plist
set -euo pipefail
cd "$(dirname "$0")"

NAME=Fumes
VERSION="${VERSION:-0.1.0}"
FLAGS=(-c release -Xswiftc -Osize -Xlinker -dead_strip)

if [[ " $* " == *" --native "* ]]; then
  swift build "${FLAGS[@]}"
  BIN=.build/release/$NAME
else
  # One native build per architecture, then lipo. Passing both --arch flags to
  # a single swift build switches to XCBuild, which breaks on some Xcode versions.
  SLICES=()
  for ARCH in arm64 x86_64; do
    swift build "${FLAGS[@]}" --arch "$ARCH"
    SLICES+=("$(swift build "${FLAGS[@]}" --arch "$ARCH" --show-bin-path)/$NAME")
  done
  BIN=.build/universal/$NAME
  mkdir -p "${BIN:h}"
  lipo -create "${SLICES[@]}" -output "$BIN"
fi

APP=dist/$NAME.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Paper Mono (SIL OFL 1.1), registered at launch by PaperMono.register().
mkdir -p "$APP/Contents/Resources/Fonts"
cp Resources/Fonts/*.ttf Resources/Fonts/OFL.txt "$APP/Contents/Resources/Fonts/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>com.harshpreet931.fumes</string>
  <key>CFBundleExecutable</key><string>$NAME</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict></plist>
PLIST
strip -x "$APP/Contents/MacOS/$NAME"
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "Built $APP ($VERSION, $(du -sh "$APP" | cut -f1))"

if [[ " $* " == *" --zip "* ]]; then
  rm -f "dist/$NAME.zip"
  ditto -c -k --keepParent "$APP" "dist/$NAME.zip"
  echo "Zipped dist/$NAME.zip ($(shasum -a 256 "dist/$NAME.zip" | cut -d' ' -f1))"
fi
