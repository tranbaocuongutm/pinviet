#!/bin/sh
# Dựng ứng dụng và bàn phím iOS. Cần xcodegen.
#   scripts/build-ios-sim.sh          chạy trên máy ảo
#   scripts/build-ios-sim.sh device   dựng cho iPhone thật, chưa ký, để kiểm trước khi đưa lên App Store
set -eu
cd "$(dirname "$0")/.."
export IPHONEOS_DEPLOYMENT_TARGET=16.0
if [ "${1:-}" = device ]; then
  rust=aarch64-apple-ios sdk=iphoneos sign=NO
else
  rust=aarch64-apple-ios-sim sdk=iphonesimulator sign=YES
fi
scripts/get-speech.sh
cargo build --release -p pinviet-ffi --features speech --target $rust
(cd apps/ios && xcodegen generate -q)
xcodebuild -quiet -project apps/ios/PinViet.xcodeproj -scheme PinViet -sdk $sdk -configuration Release \
  -derivedDataPath build/ios ARCHS=arm64 CODE_SIGNING_ALLOWED=$sign CODE_SIGN_IDENTITY=- \
  MARKETING_VERSION="${PINVIET_VERSION:-0.1.0}" CURRENT_PROJECT_VERSION="${PINVIET_BUILD:-1}" build
echo "Đã dựng build/ios/Build/Products/Release-$sdk/PinViet.app"
