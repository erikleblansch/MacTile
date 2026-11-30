#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $(uname -s) != Darwin ]]; then
    echo 'Packaging requires macOS and Xcode.' >&2
    exit 1
fi

mode=${1:---universal}
case "$mode" in
    --universal) architectures=(arm64 x86_64) ;;
    --native) architectures=("$(uname -m)") ;;
    *) echo 'Usage: bash scripts/package.sh [--universal|--native]' >&2; exit 2 ;;
esac

work=$(mktemp -d)
trap 'rm -r "$work"' EXIT
bundle="$work/MacTile.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" dist
cp Packaging/Info.plist "$bundle/Contents/Info.plist"
cp LICENSE "$bundle/Contents/Resources/LICENSE"
cp Packaging/MacTile.icns Packaging/MacTileMenuTemplate.pdf "$bundle/Contents/Resources/"
sdk_version=$(xcrun --sdk macosx --show-sdk-version)
if (( ${sdk_version%%.*} >= 26 )) && xcrun --find actool >/dev/null 2>&1; then
    mkdir -p "$work/MacTile.icon/Assets" "$work/icon-assets"
    cp Packaging/MacTile.icon/icon.json "$work/MacTile.icon/"
    cp .github/assets/MacTile.png "$work/MacTile.icon/Assets/"
    xcrun actool --compile "$work/icon-assets" --platform macosx --target-device mac \
        --minimum-deployment-target 15.0 --app-icon MacTile \
        --output-partial-info-plist "$work/icon-info.plist" "$work/MacTile.icon"
    cp "$work/icon-assets/Assets.car" "$bundle/Contents/Resources/"
    /usr/libexec/PlistBuddy -c 'Add :CFBundleIconName string MacTile' "$bundle/Contents/Info.plist"
elif [[ ${MAC_TILE_REQUIRE_MODERN_ICON:-false} == true ]]; then
    echo 'The release icon requires Xcode 26 or later.' >&2
    exit 1
fi
plutil -lint "$bundle/Contents/Info.plist"
binaries=()
for architecture in "${architectures[@]}"; do
    flags=(--configuration release --triple "$architecture-apple-macosx15.0" --scratch-path ".build/package-$architecture")
    swift build "${flags[@]}" --product MacTile
    bin=$(swift build "${flags[@]}" --show-bin-path)
    binaries+=("$bin/MacTile")
done
xcrun lipo -create "${binaries[@]}" -output "$bundle/Contents/MacOS/MacTile"
for architecture in "${architectures[@]}"; do
    xcrun lipo "$bundle/Contents/MacOS/MacTile" -verify_arch "$architecture"
done
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"

version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$bundle/Contents/Info.plist")
zip="MacTile-$version-${mode#--}.zip"
ditto -c -k --keepParent "$bundle" "dist/$zip"
(cd dist && shasum -a 256 "$zip" > "$zip.sha256")
echo "dist/$zip"
