#!/bin/sh
# Dựng PinViet.app vào build/. Không tự cài. Có data/dict.txt thì đóng gói kèm.
set -eu
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=13.0
app=build/PinViet.app/Contents
rm -rf build/PinViet.app; mkdir -p "$app/MacOS" "$app/Resources"
cp apps/macos/Info.plist "$app/"
cp apps/macos/Resources/* "$app/Resources/"
if [ -n "${PINVIET_VERSION:-}" ]; then
  plutil -replace CFBundleShortVersionString -string "$PINVIET_VERSION" "$app/Info.plist"
  plutil -replace CFBundleVersion -string "${PINVIET_BUILD:-1}" "$app/Info.plist"
fi
if [ -f data/dict.txt ]; then cp data/dict.txt data/NOTICE.md "$app/Resources/"; fi
# PINVIET_ARCHS="arm64 x86_64" để dựng bản chạy được trên cả hai loại máy Mac.
set --
for arch in ${PINVIET_ARCHS:-$(uname -m)}; do
  [ "$arch" = arm64 ] && rust=aarch64 || rust=x86_64
  cargo build --release -p pinviet-ffi --target "$rust-apple-darwin"
  swiftc -O -swift-version 5 -target "$arch-apple-macos13.0" -module-name PinViet \
    -import-objc-header crates/ffi/include/pinviet.h apps/apple-shared/*.swift apps/macos/Sources/*.swift \
    "target/$rust-apple-darwin/release/libpinviet.a" -o "build/PinViet-$arch"
  set -- "$@" "build/PinViet-$arch"
done
lipo -create "$@" -output "$app/MacOS/PinViet"
rm "$@"
codesign --force --sign - build/PinViet.app
echo "Đã dựng build/PinViet.app"
