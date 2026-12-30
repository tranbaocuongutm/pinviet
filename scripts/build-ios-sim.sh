#!/bin/sh
# Dựng ứng dụng và bàn phím iOS cho Simulator (arm64). Cần xcodegen.
set -eu
cd "$(dirname "$0")/.."
export IPHONEOS_DEPLOYMENT_TARGET=16.0
cargo build --release -p pinviet-ffi --target aarch64-apple-ios-sim
(cd apps/ios && xcodegen generate -q)
xcodebuild -quiet -project apps/ios/PinViet.xcodeproj -scheme PinViet -sdk iphonesimulator \
  -configuration Release -derivedDataPath build/ios ARCHS=arm64 CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- build
echo "Đã dựng build/ios/Build/Products/Release-iphonesimulator/PinViet.app"
