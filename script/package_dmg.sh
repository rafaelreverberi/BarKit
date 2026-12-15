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
wallpaper="$root/BarKit/Assets.xcassets/ProBlack.imageset/ProBlack.jpg"
for scale in 1 2; do
  size="$((720 * scale))x$((420 * scale))"
  magick "$wallpaper" -resize "${size}^" -gravity center -extent "$size" \
    -fill 'rgba(0,0,0,0.30)' -colorize 30% -gravity northwest \
    -draw "scale $scale,$scale fill 'rgba(0,0,0,0.34)' stroke 'rgba(255,255,255,0.16)' stroke-width 1 roundrectangle 289,191 431,245 27,27" \
    -draw "scale $scale,$scale fill none stroke '#edf3ff' stroke-width 2.5 stroke-linecap round stroke-linejoin round path 'M 326,218 L 392,218 M 380,206 L 392,218 L 380,230'" \
    -font /System/Library/Fonts/HelveticaNeue.ttc -gravity north \
    -fill '#d5d9e4' -pointsize "$((15 * scale))" -annotate "+0+$((322 * scale))" 'Drag BarKit to Applications' \
    "$art/backdrop.png"

  swift script/dmg_title_mask.swift "$scale" "$art/title-mask.png"

  # Layer a refracted fill, a soft shadow and opposing highlights inside the rounded letters.
  magick xc:'#faffff' xc:'#e3f5ff' xc:'#7999bc' xc:'#3a4e6d' xc:'#899fba' xc:'#cfe6ff' \
    -append -filter Cubic -resize "$((720 * scale))x$((53 * scale))!" \
    -background '#435973' -gravity northwest -splice "0x$((43 * scale))" \
    -extent "$size" "$art/title-gradient.png"
  magick "$art/backdrop.png" -blur "0x$((4 * scale))" "$art/title-gradient.png" \
    -define compose:args=70,30 -compose Blend -composite \
    "$art/title-mask.png" -alpha off -compose CopyOpacity -composite "$art/title-fill.png"

  magick "$art/title-mask.png" -background black -gravity northwest \
    -splice "$((2 * scale))x$((3 * scale))" -extent "$size" \
    -blur "0x$((5 * scale))" -evaluate Multiply 0.80 "$art/title-shadow-mask.png"
  magick -size "$size" xc:'#02050d' "$art/title-shadow-mask.png" \
    -alpha off -compose CopyOpacity -composite "$art/title-shadow.png"

  magick "$art/title-mask.png" \
    \( +clone -background black -gravity northwest -splice "${scale}x$((2 * scale))" -extent "$size" \) \
    -compose MinusDst -composite -blur "0x$scale" "$art/top-light-mask.png"
  magick -size "$size" xc:'#f0fbff' "$art/top-light-mask.png" \
    -alpha off -compose CopyOpacity -composite "$art/top-light.png"
  magick "$art/title-mask.png" \
    \( +clone -background black -gravity southeast -splice "${scale}x$((2 * scale))" -extent "$size" \) \
    -compose MinusDst -composite -blur "0x$scale" "$art/bottom-light-mask.png"
  magick -size "$size" xc:'#a9c9ed' "$art/bottom-light-mask.png" \
    -alpha off -compose CopyOpacity -composite "$art/bottom-light.png"

  magick "$art/backdrop.png" "$art/title-shadow.png" -compose over -composite \
    "$art/title-fill.png" -composite "$art/bottom-light.png" -composite \
    "$art/top-light.png" -composite "$art/ProBlack-$scale.png"
done
tiffutil -cathidpicheck "$art/ProBlack-1.png" "$art/ProBlack-2.png" -out "$art/ProBlack.tiff"

uvx --from dmgbuild==1.6.7 dmgbuild -s script/dmg_settings.py \
  -D "app=$app" -D "background=$art/ProBlack.tiff" 'BarKit' "$art/$name"
hdiutil verify "$art/$name"
mv "$art/$name" "$dmg"
(cd "$output" && shasum -a 256 "$name" > SHA256SUMS.txt)
printf 'Disk image: %s\n' "$dmg"
