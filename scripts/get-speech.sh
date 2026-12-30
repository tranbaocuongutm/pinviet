#!/bin/sh
# Tải mô hình nghe tiếng Việt và tiếng Trung (đúng phiên bản đã ghim, có kiểm mã băm), xếp lại
# cho nhẹ rồi để vào data/speech/.
set -eu
cd "$(dirname "$0")/.."
from=https://huggingface.co/TelegramMessenger/TinyASR/resolve/0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239/models
mkdir -p data/downloads/speech data/speech
fetch() { # tên gốc, tên mới, sha256
  z=data/downloads/speech/$1.gz
  [ -f "$z" ] || { curl -fsSL --retry 3 "$from/$1.gz" -o "$z.new" && mv "$z.new" "$z"; }
  sum=$( (shasum -a 256 "$z" 2>/dev/null || sha256sum "$z") | cut -d' ' -f1)
  [ "$sum" = "$3" ] || { echo "Sai mã băm: $z. Xoá tệp này rồi chạy lại." >&2; exit 1; }
  raw=data/downloads/speech/$1 to=data/speech/$2
  # Có rồi thì thôi, trừ khi công cụ xếp mô hình vừa đổi.
  [ "$to" -nt crates/cli/src/speech.rs ] && return
  gunzip -c "$z" > "$raw"
  case $1 in
    *.tzf) cargo run -q --release -p pinviet-cli -- pack-speech "$raw" "$to.new"; rm "$raw" ;;
    *) mv "$raw" "$to.new" ;;
  esac
  mv "$to.new" "$to"
}
fetch vi.tzf vi.tzf 57435cb0ccc03aabd571b15fe550dcb5474f7abc75d4e7f541aaa7d5cf6d25fe
fetch zh.tzf zh.tzf 533cd1ccf30fc6f4e0308dfa81f80f0323bacc51a927c1850a24e7a8e176bb59
fetch silero_vad.onnx vad.onnx 4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13
