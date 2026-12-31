#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
fuji_rev=c0c4888ac4b970b348f7361f9f61c2605e205ae6
pict_rev=c6a02bcff6e2283783695eb6e5cdf9e6201bcf3d
mkdir -p build
if [[ ! -d build/libfuji/.git ]]; then
  git clone --no-checkout https://github.com/petabyt/libfuji.git build/libfuji
fi
git -C build/libfuji checkout --detach "$fuji_rev"
git -C build/libfuji -c url.https://github.com/.insteadOf=git@github.com: submodule update --init libpict
[[ $(git -C build/libfuji/libpict rev-parse HEAD) == "$pict_rev" ]]
fuji=build/libfuji/src
pict=build/libfuji/libpict/src
work=$(mktemp -d "$PWD/build/run.XXXXXXXX")
app="$work/Payload/FujiRoll.app"
mkdir -p "$app"
flags=(-target arm64-apple-ios17.0 -isysroot "$sdk" -I"$fuji" -I"$pict" -O2)
objects=()
for f in "$pict"/{operations,packet,enums,data,enum_dump,lib,canon,liveview,ml,conv,generic,transport,ip,no_usb}.c \
         "$fuji"/{fuji,data,discovery,fuji_usb,exif,fp_d185,fp_data,fp_xml,ezxml}.c camera.c; do
  obj="$work/${f//\//_}.o"
  xcrun --sdk iphoneos clang "${flags[@]}" -c "$f" -o "$obj"
  objects+=("$obj")
done
xcrun --sdk iphoneos swiftc -parse-as-library -sdk "$sdk" -target arm64-apple-ios17.0 \
  -O -module-cache-path "$PWD/build/cache" -import-objc-header bridge.h \
  App.swift "${objects[@]}" -Xlinker -dead_strip -o "$app/FujiRoll"
cp Info.plist FujiLicense.txt PictLicense.txt "$app/"
codesign -f -s - "$app"
codesign --verify --strict "$app"
(cd "$work" && zip -q -X -r FujiRoll.ipa Payload -x "*/._*")
unzip -tq "$work/FujiRoll.ipa"
mv "$work/FujiRoll.ipa" build/FujiRoll.ipa
echo "Ready for signing: $PWD/build/FujiRoll.ipa"
