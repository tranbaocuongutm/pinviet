#!/bin/sh
# Tải từ điển nguồn (đúng phiên bản đã ghim, có kiểm mã băm) rồi tạo data/dict.txt và dict.bin.
set -eu
cd "$(dirname "$0")/.."
fetch() { # tệp, địa chỉ, sha256
  mkdir -p "$(dirname "$1")"
  [ -f "$1" ] || curl -fsSL --retry 3 "$2" -o "$1"
  sum=$( (shasum -a 256 "$1" 2>/dev/null || sha256sum "$1") | cut -d' ' -f1)
  [ "$sum" = "$3" ] || { echo "Sai mã băm: $1. Xoá tệp này rồi chạy lại." >&2; exit 1; }
}
fetch data/downloads/cvdict/CVDICT.u8 \
  https://raw.githubusercontent.com/ph0ngp/CVDICT/c379d909e308343a247e51619f7839a2060a271c/CVDICT.u8 \
  4dde4b204193efa9c192d7f7daeab1bb579c8ccd7c41ed90d1b6caee22ba0948
fetch data/downloads/jieba/dict.txt \
  https://raw.githubusercontent.com/fxsjy/jieba/67fa2e36e72f69d9134b8a1037b83fbb070b9775/jieba/dict.txt \
  7197c3211ddd98962b036cdf40324d1ea2bfaa12bd028e68faa70111a88e12a8
cargo run -q --release -p pinviet-cli -- import data/downloads/cvdict/CVDICT.u8 data/downloads/jieba/dict.txt > data/dict.txt.new
mv data/dict.txt.new data/dict.txt
# Bản lập sẵn bảng tra: bàn phím mở ra dùng ngay, không dựng gì trong RAM.
cargo run -q --release -p pinviet-cli -- pack data/dict.txt data/dict.bin.new
mv data/dict.bin.new data/dict.bin
echo "Đã tạo data/dict.txt: $(grep -c '|' data/dict.txt) mục"
