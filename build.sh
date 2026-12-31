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
for arch in arm64 x86_64; do
    xcrun swiftc -swift-version 5 -target "$arch-apple-macosx14.0" -O \
        -file-prefix-map "$PWD"=. Sources/*.swift -o "$stage/$arch" -module-name KlipperVista
done
xcrun lipo -create "$stage/arm64" "$stage/x86_64" -output "$app/Contents/MacOS/KlipperVista"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --all-architectures "$app"
(cd "$stage" && zip -Xqr ../Klipper-Vista-1.0-macOS.zip "Klipper Vista.app" -FS)
shasum -a 256 build/Klipper-Vista-1.0-macOS.zip
