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
catalog="$stage/Assets.xcassets"
icons="$catalog/AppIcon.appiconset"
mkdir -p "$icons"
echo '{"info":{"author":"xcode","version":1}}' > "$catalog/Contents.json"
{
    printf '{"images":['
    sep=""
    for size in 16 32 128 256 512; do
        for scale in 1 2; do
            px=$((size * scale))
            file="icon_${size}_${scale}.png"
            sips -z "$px" "$px" Resources/AppIcon.png --out "$icons/$file" >/dev/null
            printf '%s{"filename":"%s","idiom":"mac","size":"%sx%s","scale":"%sx"}' "$sep" "$file" "$size" "$size" "$scale"
            sep=","
        done
    done
    echo '],"info":{"version":1,"author":"xcode"}}'
} > "$icons/Contents.json"
xcrun actool "$catalog" --compile "$app/Contents/Resources" --platform macosx \
    --target-device mac --minimum-deployment-target 14.0 --app-icon AppIcon \
    --output-partial-info-plist "$stage/Icon.plist" --output-format human-readable-text
test -s "$app/Contents/Resources/AppIcon.icns"
test -s "$app/Contents/Resources/Assets.car"
for arch in arm64 x86_64; do
    xcrun swiftc -swift-version 5 -target "$arch-apple-macosx14.0" -O \
        -file-prefix-map "$PWD"=. Sources/*.swift -o "$stage/$arch" -module-name KlipperVista
done
xcrun lipo -create "$stage/arm64" "$stage/x86_64" -output "$app/Contents/MacOS/KlipperVista"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --all-architectures "$app"
(cd "$stage" && zip -Xqr archive.zip "Klipper Vista.app")
mv "$stage/archive.zip" build/Klipper-Vista-1.3-macOS.zip
shasum -a 256 build/Klipper-Vista-1.3-macOS.zip
