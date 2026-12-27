#!/bin/bash
set -euo pipefail
[[ $(uname -s) == Darwin ]] || { echo 'Apple Xcode/macOS required to build iOS WebM XCFramework' >&2; exit 2; }
HERE=$(cd "$(dirname "$0")" && pwd)
[[ $# -ge 1 ]] || { echo 'Pass the clean local official libvpx v1.17.0 checkout' >&2; exit 2; }
SRC=$(cd "$1" && pwd)
OUT="$HERE/../Vendor/GrapseeWebM.xcframework"
if [[ $# -ge 2 ]]; then OUT="$2"; fi
[[ ! -e "$OUT" ]] || { echo 'Choose a new XCFramework destination' >&2; exit 2; }
[[ $(git -C "$SRC" rev-parse HEAD) == 6df3ec34557879fff673706f4a1d9fbd0f3a6f0e ]]
[[ $(git -C "$SRC" rev-parse HEAD^{tree}) == f83d33a1ba18b3a203e43596b5223042b62417a3 ]]
[[ -z $(git -C "$SRC" status --porcelain) ]]
[[ $(shasum -a 256 "$SRC/LICENSE" | awk '{print $1}') == 8267348d5af1262c11d1a08de2f5afc77457755f1ac658627dd9acf71011d615 ]]
[[ $(shasum -a 256 "$SRC/PATENTS" | awk '{print $1}') == cc3273e0694ea5896145e0677699b53471b03ea43021ddc50e7923fbb9f5023c ]]
WORK=$(mktemp -d);trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/headers" "$(dirname "$OUT")";cp "$HERE/grapsee_webm.h" "$WORK/headers/"
cat > "$WORK/headers/module.modulemap" <<'MAP'
module GrapseeWebM {
  header "grapsee_webm.h"
  export *
}
MAP
build_one(){
    local label="$1" sdk="$2" target="$3" b="$WORK/$1"
    mkdir -p "$b"; local root clang clangxx ar ranlib
    root=$(xcrun --sdk "$sdk" --show-sdk-path);clang=$(xcrun --sdk "$sdk" --find clang);clangxx=$(xcrun --sdk "$sdk" --find clang++)
    ar=$(xcrun --sdk "$sdk" --find ar);ranlib=$(xcrun --sdk "$sdk" --find ranlib)
    (
       cd "$b"
       CC="$clang" CXX="$clangxx" AR="$ar" RANLIB="$ranlib" LD="$clang" "$SRC/configure" --target=generic-gnu \
         --disable-vp9 --disable-vp8-decoder --disable-examples --disable-tools --disable-docs --disable-unit-tests --disable-webm-io \
         --disable-shared --enable-static --enable-pic \
         --extra-cflags="-target $target -isysroot $root" --extra-cxxflags="-target $target -isysroot $root" \
         --extra-ldflags="-target $target -isysroot $root"
       make -j 2 libvpx.a
       "$clang" -target "$target" -isysroot "$root" -std=c11 -O2 -I "$SRC" -I "$b" -c "$HERE/grapsee_webm.c" -o grapsee_webm.o
       xcrun --sdk "$sdk" libtool -static -o libGrapseeWebM.a grapsee_webm.o libvpx.a
       xcrun --sdk "$sdk" lipo -info libGrapseeWebM.a
    )
}
build_one device iphoneos arm64-apple-ios16.0
build_one sim-arm iphonesimulator arm64-apple-ios16.0-simulator
build_one sim-x86 iphonesimulator x86_64-apple-ios16.0-simulator
xcrun lipo -create "$WORK/sim-arm/libGrapseeWebM.a" "$WORK/sim-x86/libGrapseeWebM.a" -output "$WORK/libGrapseeWebM-simulator.a"
xcodebuild -create-xcframework -library "$WORK/device/libGrapseeWebM.a" -headers "$WORK/headers" \
    -library "$WORK/libGrapseeWebM-simulator.a" -headers "$WORK/headers" -output "$WORK/GrapseeWebM.xcframework"
mv "$WORK/GrapseeWebM.xcframework" "$OUT"
cp "$HERE/LICENSE.libvpx" "$OUT/LICENSE.libvpx";cp "$HERE/PATENTS.libvpx" "$OUT/PATENTS.libvpx"
echo "Prepared optional static GrapseeWebM module: $OUT"
