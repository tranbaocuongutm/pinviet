#!/bin/sh
# Dựng build/PinViet.app: app mở là dùng, bên trong có sẵn bộ gõ. Không tự cài.
set -eu
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=13.0
app=build/PinViet.app
ime=$app/Contents/Resources/BoGo/PinViet.app
rm -rf "$app"
[ ! -f data/dict.bin ] || dict="data/dict.bin data/NOTICE.md"

# bundle <chỗ đặt> <thư mục mã nguồn> <Info.plist>
bundle() {
  mkdir -p "$1/Contents/MacOS" "$1/Contents/Resources"
  cp "$3" "$1/Contents/Info.plist"
  if [ -n "${PINVIET_VERSION:-}" ]; then
    plutil -replace CFBundleShortVersionString -string "$PINVIET_VERSION" "$1/Contents/Info.plist"
    plutil -replace CFBundleVersion -string "${PINVIET_BUILD:-1}" "$1/Contents/Info.plist"
  fi
  out=$1/Contents/MacOS/PinViet
  # PINVIET_ARCHS="arm64 x86_64" để dựng bản chạy được trên cả hai loại máy Mac.
  for arch in ${PINVIET_ARCHS:-$(uname -m)}; do
    [ "$arch" = arm64 ] && rust=aarch64-apple-darwin || rust=x86_64-apple-darwin
    cargo build --release -p pinviet-ffi --target "$rust"
    swiftc -O -swift-version 5 -target "$arch-apple-macos13.0" -module-name PinViet \
      -import-objc-header crates/ffi/include/pinviet.h apps/apple-shared/*.swift apps/macos/Shared/*.swift \
      "$2"/*.swift "target/$rust/release/libpinviet.a" -o "$out-$arch"
  done
  lipo -create "$out"-* -output "$out"
  rm "$out"-*
  strip -x "$out"
}

bundle "$ime" apps/macos/Sources apps/macos/Info.plist
cp apps/macos/Resources/* ${dict:-} "$ime/Contents/Resources/"
codesign --force --sign - "$ime"
bundle "$app" apps/macos/App apps/macos/App/Info.plist
cp apps/macos/Resources/PinViet.icns assets/ceestudio.svg data/ghi-cong.txt "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "Đã dựng $app"
