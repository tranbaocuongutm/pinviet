#!/bin/sh
# Dựng lõi thành WebAssembly cho apps/web.
set -eu
cd "$(dirname "$0")/.."
cargo build --release -p pinviet-ffi --target wasm32-unknown-unknown
cp target/wasm32-unknown-unknown/release/pinviet.wasm apps/web/
if [ -f data/dict.txt ]; then cp data/dict.txt data/NOTICE.md apps/web/; fi
echo "Xong. Chạy: python3 -m http.server 8765 --directory apps/web"
