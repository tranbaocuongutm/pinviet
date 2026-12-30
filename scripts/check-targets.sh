#!/bin/sh
# Kiểm tra lõi biên dịch được cho mọi nền tảng đích (chưa liên kết thành ứng dụng).
set -eu
cd "$(dirname "$0")/.."
for t in aarch64-apple-ios aarch64-apple-ios-sim aarch64-apple-darwin x86_64-apple-darwin \
         x86_64-pc-windows-msvc x86_64-pc-windows-gnu aarch64-linux-android armv7-linux-androideabi x86_64-linux-android; do
  cargo check -q -p pinviet-ffi --features speech --target "$t"
  echo "ok  $t"
done
