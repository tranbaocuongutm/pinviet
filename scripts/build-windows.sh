#!/bin/sh
# Dựng bộ gõ TSF cho Windows x64 bằng MinGW. Kết quả: build/windows/
set -eu
cd "$(dirname "$0")/.."
cargo rustc -q --release -p pinviet-ffi --target x86_64-pc-windows-gnu --crate-type staticlib
mkdir -p build/windows
x86_64-w64-mingw32-windres apps/windows/pinviet.rc -I apps/windows -O coff -o build/windows/pinviet.res
x86_64-w64-mingw32-g++ -std=c++17 -O2 -Wall -Wextra -Wno-unused-parameter -Wno-missing-field-initializers -shared -static -municode \
  -DUNICODE -D_UNICODE -DWINVER=0x0A00 -D_WIN32_WINNT=0x0A00 -Icrates/ffi/include \
  apps/windows/*.cpp apps/windows/pinviet.def build/windows/pinviet.res target/x86_64-pc-windows-gnu/release/libpinviet.a \
  -lole32 -loleaut32 -luuid -lgdi32 -luser32 -lshell32 -ladvapi32 -lws2_32 -luserenv -lntdll -lbcrypt -lsynchronization \
  -s -o build/windows/PinViet.dll
rm build/windows/pinviet.res
cp apps/windows/*.bat build/windows/
if [ -f data/dict.txt ]; then cp data/dict.txt data/NOTICE.md build/windows/; fi
echo "Đã dựng build/windows/PinViet.dll"
