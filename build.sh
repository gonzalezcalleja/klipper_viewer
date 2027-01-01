#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export COPYFILE_DISABLE=1
mkdir -p build
stage=$(mktemp -d build/stage.XXXXXX)
trap 'rm -rf "$stage"' EXIT
app="$stage/Klipper Vista.app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
mkdir -p "$app/Contents/Resources"
cp -R Resources/*.lproj "$app/Contents/Resources/"
icons="$stage/AppIcon.iconset"
mkdir -p "$icons"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Resources/AppIcon.png --out "$icons/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" Resources/AppIcon.png --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/AppIcon.icns"
for arch in arm64 x86_64; do
    xcrun swiftc -swift-version 5 -target "$arch-apple-macosx14.0" -O \
        -file-prefix-map "$PWD"=. Sources/*.swift -o "$stage/$arch" -module-name KlipperVista
done
xcrun lipo -create "$stage/arm64" "$stage/x86_64" -output "$app/Contents/MacOS/KlipperVista"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --all-architectures "$app"
(cd "$stage" && zip -Xqr archive.zip "Klipper Vista.app")
mv "$stage/archive.zip" build/Klipper-Vista-1.2-macOS.zip
shasum -a 256 build/Klipper-Vista-1.2-macOS.zip
