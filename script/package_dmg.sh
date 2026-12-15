#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
root="$PWD"
output="$root/build/distribution"
mkdir -p "$output"

plist=BarKit/Info.plist
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$plist")
derived="$output/DerivedData"
app="$derived/Build/Products/Release/BarKit.app"
name="BarKit-${version}-macOS-Universal.dmg"
dmg="$output/$name"

xcodebuild -project BarKit.xcodeproj -scheme BarKit -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$derived" \
  'ARCHS=arm64 x86_64' ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- build
codesign --verify --deep --strict "$app"
architectures=$(lipo -archs "$app/Contents/MacOS/BarKit")
if [[ "$architectures" != "x86_64 arm64" && "$architectures" != "arm64 x86_64" ]]; then
  printf 'Expected an Intel and Apple Silicon build, got %s\n' "$architectures" >&2
  exit 1
fi

art="$(mktemp -d "$output/.art.XXXXXX")"
trap 'rm -rf "$art"' EXIT
background="$root/script/dmg_assets/ProBlack.png"
magick "$background" -resize 720x420 "$art/ProBlack-1x.png"
tiffutil -cathidpicheck "$art/ProBlack-1x.png" "$background" -out "$art/ProBlack.tiff"

uvx --from dmgbuild==1.6.7 dmgbuild -s script/dmg_settings.py \
  -D "app=$app" -D "background=$art/ProBlack.tiff" 'BarKit' "$art/$name"
hdiutil verify "$art/$name"
mv "$art/$name" "$dmg"
(cd "$output" && shasum -a 256 "$name" > SHA256SUMS.txt)
printf 'Disk image: %s\n' "$dmg"
